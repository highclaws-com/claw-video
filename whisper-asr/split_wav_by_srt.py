#!/usr/bin/env python3
"""
Split a WAV into back-to-back chunks near SRT sentence ends.

Every sample of the input lands in exactly one chunk, so joining the chunks gives back the
input: nothing is repeated and nothing is lost. SRT times are only approximate, so each cut
moves to the quietest spot nearby. Cuts also fall on whole video frames, so a clip rendered
from a chunk is exactly as long as the chunk.
"""
import argparse
import os

import numpy as np
import pysrt
import soundfile as sf


def sentence_ends(filename):
    """Sorted sentence end times in seconds."""
    return sorted({sub.end.ordinal / 1000.0 for sub in pysrt.open(filename, encoding="utf-8")})


def frame_loudness(audio, sample_rate, fps, window=0.12):
    """Loudness in dB of the `window` seconds around each video frame boundary."""
    power = np.concatenate([[0.0], np.cumsum(np.mean(audio.astype(np.float64) ** 2, axis=1))])
    centers = np.round(np.arange(int(len(audio) / sample_rate * fps) + 1) * sample_rate / fps)
    half = window * sample_rate / 2
    lo = np.clip(centers - half, 0, len(audio)).astype(int)
    hi = np.clip(centers + half, 0, len(audio)).astype(int)
    mean = (power[hi] - power[lo]) / np.maximum(hi - lo, 1)
    return 10 * np.log10(np.maximum(mean, 1e-7))  # -70 dB floor: all silence is equally good


def quietest(loudness, lo, hi, target=None):
    """Quietest frame boundary in [lo, hi]. Near-ties go to the one closest to `target`."""
    frames = np.arange(lo, hi + 1)
    target = (lo + hi) / 2 if target is None else target
    return int(frames[np.argmin(loudness[frames] + 0.2 * np.abs(frames - target))])


def find_cuts(ends, loudness, total, min_len, max_len, search):
    """Cut positions as video frame numbers. `total` is the audio length in frames (float)."""
    pause = np.median(loudness) - 30  # well below normal speech
    cuts, start = [], 0
    while True:
        remaining = total - start
        inside = [e for e in ends if start + min_len / 2 <= e <= min(start + max_len, total)]
        long_enough = [e for e in inside if e >= start + min_len]
        target = long_enough[0] if long_enough else (inside[-1] if inside else None)

        # Finish here rather than leave a tail that is too short to be its own chunk
        if remaining <= max_len and (target is None or total - target < min_len):
            return cuts

        def best_spot(lo, hi, target=None):
            # Don't leave a tiny last chunk
            hi = int(min(hi, total - min_len / 2, np.ceil(total) - 1))
            lo = min(max(int(np.ceil(lo)), start + 1), hi)
            return quietest(loudness, lo, hi, target)

        if target is not None:
            # Whisper also ends subtitles mid-sentence, where there is no pause. Take the first
            # end that has a real pause, or the quietest one if none does.
            options = [e for e in long_enough if total - e >= min_len] or [target]
            spots = [
                best_spot(max(start + min_len / 2, e - search), min(start + max_len, e + search), e)
                for e in options
            ]
            start = next((s for s in spots if loudness[s] <= pause), min(spots, key=lambda s: loudness[s]))
        else:
            # No usable sentence end (one very long subtitle, or a bad SRT): use any pause
            start = best_spot(start + min_len, start + max_len)
        cuts.append(start)


def main():
    parser = argparse.ArgumentParser(description="Split WAV into chunks based on SRT boundaries")
    parser.add_argument("--audio", default="../output/speech-norm.wav", help="Input audio file")
    parser.add_argument("--srt", default="../output/speech.srt", help="Input SRT file")
    parser.add_argument("--out_dir", default="../output", help="Output directory for chunks")
    parser.add_argument("--min_duration", type=float, default=5.0, help="Target minimum chunk duration in seconds")
    parser.add_argument("--max_duration", type=float, default=12.0, help="Maximum chunk duration in seconds")
    parser.add_argument("--fps", type=int, default=25, help="Avatar video frame rate; cuts fall on whole frames")
    parser.add_argument("--search", type=float, default=0.4, help="How far from an SRT time to look for a quiet spot, in seconds")
    args = parser.parse_args()
    if not 0 < args.min_duration <= args.max_duration / 2:
        parser.error("--min_duration must be above 0 and at most half of --max_duration")

    subtype = sf.info(args.audio).subtype
    audio, sample_rate = sf.read(args.audio, dtype="int16" if subtype == "PCM_16" else "float64", always_2d=True)
    if len(audio) == 0:
        parser.error(f"{args.audio} is empty")
    scale = 32768.0 if audio.dtype == np.int16 else 1.0

    fps = args.fps
    cuts = find_cuts(
        [end * fps for end in sentence_ends(args.srt)],
        frame_loudness(audio / scale, sample_rate, fps),
        len(audio) / sample_rate * fps,
        args.min_duration * fps, args.max_duration * fps, args.search * fps,
    )
    edges = [0] + [round(cut * sample_rate / fps) for cut in cuts] + [len(audio)]
    if any(a >= b for a, b in zip(edges, edges[1:])):
        raise RuntimeError(f"Bad cut points: {edges}")
    print(f"Divided into {len(edges) - 1} chunks.")

    # Write everything under hidden names first: gen.sh skips this step once any smart_chunk
    # exists, so an interrupted run must not leave a partial set behind.
    names = [f"smart_chunk_{i + 1:03d}.wav" for i in range(len(edges) - 1)]
    for name, a, b in zip(names, edges, edges[1:]):
        print(f"Generating {name} ({a / sample_rate:.2f}s to {b / sample_rate:.2f}s) ...")
        sf.write(os.path.join(args.out_dir, "." + name), audio[a:b], sample_rate, subtype=subtype)
    for name in names:
        os.replace(os.path.join(args.out_dir, "." + name), os.path.join(args.out_dir, name))

    print("Done! The chunks join back into the input with no overlap.")


if __name__ == "__main__":
    main()
