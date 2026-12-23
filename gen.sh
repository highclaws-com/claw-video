set -e

if [ "$#" -ne 3 ]; then
	echo "Usage: $0 <avatar-input.json> <reference.mp3> <reference.txt>"
	exit 2
fi

AVATAR_INPUT_JSON="$1"
TTS_REF_AUDIO="$2"
TTS_REF_TEXT="$3"
OUTPUT_DIR=$(pwd)/output
mkdir -p "$OUTPUT_DIR"

# TTS
if [ -f "$OUTPUT_DIR/speech.wav" ]; then
	echo "Skip TTS: speech.wav already exists"
else
	CUDA_DEVICE_ORDER=PCI_BUS_ID CUDA_VISIBLE_DEVICES=0,1,3,4 \
	PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True \
	python drama3-tts/clone.py \
	--text_file drama3-tts/input-long.txt --language Chinese \
	--ref_audio "$TTS_REF_AUDIO" --ref_text "$TTS_REF_TEXT" \
	--output "$OUTPUT_DIR/speech.wav"


	# CUDA_VISIBLE_DEVICES=2 python qwen-tts/clone.py \
	# --text_file qwen-tts/input-long.txt --language Chinese \
	# --ref_audio "$TTS_REF_AUDIO" --ref_text "$TTS_REF_TEXT" \
	# --output "$OUTPUT_DIR/speech.wav"
fi

# Normalize loudness
if [ -f "$OUTPUT_DIR/speech-norm.wav" ]; then
	echo "Skip normalize: speech-norm.wav already exists"
else
	ffmpeg -y -i "$OUTPUT_DIR/speech.wav" -af loudnorm "$OUTPUT_DIR/speech-norm.wav"
	echo "Normalized -> speech-norm.wav"
fi

# Boost volume after normalization
AUDIO_VOLUME=${AUDIO_VOLUME:-3.0}
if [ -f "$OUTPUT_DIR/speech-loud.wav" ]; then
	echo "Skip volume boost: speech-loud.wav already exists"
else
	ffmpeg -y -i "$OUTPUT_DIR/speech-norm.wav" -af "volume=$AUDIO_VOLUME" "$OUTPUT_DIR/speech-loud.wav"
	echo "Volume boosted (${AUDIO_VOLUME}x) -> speech-loud.wav"
fi

# ASR a .srt timeline
if [ -f "$OUTPUT_DIR/speech.srt" ]; then
	echo "Skip ASR: speech.srt already exists"
else
	python whisper-asr/extract_srt.py \
		--audio output/speech-loud.wav \
		--output_file output/speech.srt \
		--language zh
fi

# Split the normalized and boosted speech based on SRT timeline
if ls "$OUTPUT_DIR"/smart_chunk_*.wav 1> /dev/null 2>&1; then
	echo "Skip split: smart_chunk files already exist"
else
	python whisper-asr/split_wav_by_srt.py \
		--audio output/speech-loud.wav \
		--srt output/speech.srt \
		--out_dir output \
		--min_duration 5.0 \
		--max_duration 12.0
fi

set +e
CHECKPOINT_DIR=/mnt/asus_card/hfdownloader/meituan-longcat/LongCat-Video-Avatar-1.5
GPUS=0,1,3,4
export CUDA_DEVICE_ORDER=PCI_BUS_ID

# Always use the original high-quality avatar for every chunk to prevent style drift
PREV_LAST_FRAME=$(jq -r .cond_image "$AVATAR_INPUT_JSON")

# Loop through all audio chunks
for CHUNK_FILE in "$OUTPUT_DIR"/smart_chunk_*.wav; do
	# Extract the chunk name (e.g., smart_chunk_001)
	CHUNK_BASENAME=$(basename "$CHUNK_FILE" .wav)

	# Paths for this chunk
	CHUNK_JSON="$OUTPUT_DIR/${CHUNK_BASENAME}_input.json"
	CHUNK_INPUTS_PATH="$OUTPUT_DIR/${CHUNK_BASENAME}_inputs.pt"
	CHUNK_LATENT_PATH="$OUTPUT_DIR/${CHUNK_BASENAME}_latent.pt"
	CHUNK_OUT_DIR="$OUTPUT_DIR/${CHUNK_BASENAME}_out"
	CHUNK_VIDEO_PATH="$CHUNK_OUT_DIR/ai2v_demo_1_low_vram.mp4"

	echo "=========================================="
	echo "Processing $CHUNK_BASENAME"
	echo "=========================================="

	# The final video is the single source of truth for chunk completion.
	if [ -f "$CHUNK_VIDEO_PATH" ]; then
		echo "Skip chunk: $CHUNK_VIDEO_PATH already exists"
		continue
	fi

	# Generate JSON for this chunk using the template
	# Use jq to update the JSON template cleanly
	jq --arg audio "$CHUNK_FILE" --arg img "$PREV_LAST_FRAME" \
		'.cond_audio.person1 = $audio | .cond_image = $img' \
		"$AVATAR_INPUT_JSON" > "$CHUNK_JSON"

	# Prepare
	CUDA_VISIBLE_DEVICES="$GPUS" \
	python longcat-video-avatar/run_demo_avatar_single_low_vram.py prepare \
	--input_json "$CHUNK_JSON" --checkpoint_dir "$CHECKPOINT_DIR" \
	--cache_path "$CHUNK_INPUTS_PATH"

	# Denoise
	pushd longcat-video-avatar
	CUDA_VISIBLE_DEVICES="$GPUS" PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True \
	OMP_NUM_THREADS=1 python -m torch.distributed.run --standalone --nproc_per_node=4 \
	run_demo_avatar_single_low_vram.py denoise \
	--checkpoint_dir "$CHECKPOINT_DIR" \
	--cache_path "$CHUNK_INPUTS_PATH" \
	--latent_path "$CHUNK_LATENT_PATH" \
	--context_parallel_size 4 \
	--dit_subfolder base_model_int8_dmd_merged \
	--seed "$RANDOM" \
	--text_guidance_scale 2.0 \
	--sequential_block_cpu_offload \
	--block_offload_group_size 1
	popd

	# Decode
	pushd longcat-video-avatar
	CUDA_VISIBLE_DEVICES=4 python run_demo_avatar_single_low_vram.py decode \
	--checkpoint_dir "$CHECKPOINT_DIR" \
	--cache_path "$CHUNK_INPUTS_PATH" \
	--latent_path "$CHUNK_LATENT_PATH" \
	--output_dir "$CHUNK_OUT_DIR"
	popd

	# [OPTIONAL] Extract the last frame to use as the cond_image for the next chunk
	# To enable continuous motion instead of resetting to the original avatar, uncomment the following lines:
	# PREV_LAST_FRAME="./output/${CHUNK_BASENAME}_last_frame.png"
	# if [ ! -f "$PREV_LAST_FRAME" ]; then
	# 	echo "Extracting last frame from $CHUNK_OUT_DIR/ai2v_demo_1_low_vram.mp4"
	# 	ffmpeg -y -sseof -1 -i "$CHUNK_OUT_DIR/ai2v_demo_1_low_vram.mp4" -update 1 -q:v 1 "$PREV_LAST_FRAME"
	# fi
done

echo "=========================================="
echo "Concatenating all chunks into final video"
echo "=========================================="
pushd "$OUTPUT_DIR"
# Copy only the pictures and take the sound from the chunk WAVs. Each clip's AAC audio carries a few
# ms of encoder padding, so joining those tracks makes the sound drift later at every join.
rm -f concat_list.txt concat_audio_list.txt
for CHUNK_VIDEO in smart_chunk_*_out/ai2v_demo_1_low_vram.mp4; do
	echo "file '$CHUNK_VIDEO'" >> concat_list.txt
	echo "file '${CHUNK_VIDEO%%_out/*}.wav'" >> concat_audio_list.txt
done
ffmpeg -y -f concat -safe 0 -i concat_list.txt -f concat -safe 0 -i concat_audio_list.txt \
	-map 0:v -map 1:a -c:v copy -c:a aac -ar 48000 -b:a 192k final_video.mp4
popd

echo "Done! The final video is at $OUTPUT_DIR/final_video.mp4"
