# drama3-tts

Voice cloning with Fish Audio Drama 3. See `README.md` for setup and flags. Run scripts with the
`longcat-video-cu124` conda env (`/mnt/hg_cache/anaconda3/envs/longcat-video-cu124/bin/python`).

## Emotion tags

- **English only.** Write every `[...]` emotion or delivery tag in English, even when the speech is
  Chinese: `[nervous, low voice] 触须突然一麻`, not `[紧张，压低声音] 触须突然一麻`.
- **Never use `[whisper]`**, or any other tag that asks for whispering. It sounds off with this
  voice. If a script arrives with one, replace it with a spoken emotion such as `[tense, urgent]`.
- If a script arrives with Chinese tags, translate the tags before generating. Don't change the
  spoken text.

## Pipeline

- Put the script in `drama3-tts/input-long.txt` and generate into `output/`, using the TTS step in
  `gen.sh`. Don't write custom scripts for this.
- To keep a run separate, use an `output.<run-id>/` folder, as described in `AUTOEDIT.md`.
- `gen.sh` carries on into avatar generation. If only TTS is wanted, stop after its TTS step.
