# Automated Remotion Video Editing Playbook

This playbook defines the general workflow for assembling, verifying, and handing off an editable 16:9 Remotion project from raw screen recordings, an approved voice-over WAV, a script/SRT, and an asynchronous LongCat avatar render. It complements [`README.md`](README.md) (avatar generation and single-video subtitling) and [`MATERIALS.md`](MATERIALS.md) (b-roll planning).

> **Hard rules**
> - Treat raw screen recordings, approved input audio/scripts, and active LongCat render directories as **read-only**.
> - Keep all edits, extracted clips, manifests, caches, and verification outputs inside the dedicated edit workspace (`<project-dir>`).
> - Do not export or publish a final video until the editable preview has been reviewed and export is explicitly requested.
> - Never kill, restart needlessly, or change the port of an existing Remotion Studio service that a reviewer is actively watching.

---

## 1. Workspace & Runtime Isolation

Keep three locations strictly separated:

| Location | Access | Purpose |
| --- | --- | --- |
| `<raw-dir>` (e.g. `~/Downloads`) | Read-only | Original OBS/screen MP4 captures. Never rename, overwrite, or transcode in place. |
| `<avatar-run-dir>` (e.g. `yetiarch:~/Desktop/claw-video/output.<run-id>/`) | Read-only | Asynchronous TTS/SRT and LongCat avatar generation outputs (`speech.wav`, `speech.srt`, `final_video.mp4`). |
| `<project-dir>` (e.g. `edit-assembly/`) | Read-write | Self-contained Remotion project, extracted local media, manifests, review artifacts, and `.work/` scratch space. |

### Recommended project layout

```text
<project-dir>/
├── inputs/                 # Read-only copies of approved WAV, script TXT, and verified data/benchmark notes
├── public/
│   ├── audio/              # Byte-identical copy of the approved master WAV, or of the per-line WAVs
│   ├── subtitles/          # Corrected, verified SRT
│   ├── screen/             # Silent full-frame 1920x1080 extracted MP4 excerpts
│   ├── stills/             # Optional reference-artwork PNG insets only
│   └── avatar/             # Populated later when LongCat final_video.mp4 finishes
├── src/
│   ├── index.ts            # registerRoot
│   ├── Root.tsx            # <Composition> wired to videoConfig
│   ├── video-config.ts     # Geometry, fps, durationInFrames, audio/SRT paths, subtitleLayout, avatar slot, data
│   ├── media.json          # Media bin: reel ID, source at/out seconds, kind, optional still crop, action notes
│   ├── timeline.ts         # Ordered cuts array (at seconds, clip, offset, overlays, metric cues) + frameAt()
│   ├── VideoWithSubtitles.tsx  # Tracks: Picture sequences, master Audio, optional muted Avatar, Subtitles
│   ├── Picture.tsx         # Full-canvas raw video base + floating translucent overlays
│   └── style.css           # Edge-to-edge layout and overlay styling
├── scripts/
│   ├── prepare-media.py    # Deterministic ffmpeg extraction with SHA-256 verification and atomic staging
│   ├── manifest.mjs        # Generates MANIFEST.md + manifest.json from src/
│   ├── check.mjs           # Static, hash, timing, ffprobe, and manifest consistency checks
│   └── preview-check.mjs   # Headless Chromium Studio seek, clearance, and real-time playback audit
├── review/                 # sources.json, alignment.json, screen-conform.json, preview.json, playback.json, contact sheets
├── .work/                  # Scratch frames, contact sheets, isolated caches, env script (gitignored)
├── MANIFEST.md             # Human-readable edit manifest
├── manifest.json           # Frame-accurate machine-readable manifest
└── README.md               # Project-specific edit controls and avatar attachment instructions
```

### Runtime environment isolation (`.work/env`)

Create `.work/env` inside `<project-dir>` and source it before running `npm`, `python3`, `pip`, Whisper, or Playwright so caches and temp files stay inside the workspace:

```bash
export TMPDIR="$PWD/.work/tmp"
export XDG_CACHE_HOME="$PWD/.work/cache"
export XDG_CONFIG_HOME="$PWD/.work/config"
export XDG_DATA_HOME="$PWD/.work/data"
export XDG_STATE_HOME="$PWD/.work/state"
export HOME="$PWD/.work/home"
export npm_config_cache="$PWD/.work/cache/npm"
export PYTHONDONTWRITEBYTECODE=1
export PYTHONPYCACHEPREFIX="$PWD/.work/cache/pyc"
export CUDA_CACHE_PATH="$PWD/.work/cache/cuda"
export NUMBA_CACHE_DIR="$PWD/.work/cache/numba"
export TORCH_HOME="$PWD/.work/cache/torch"
export TRITON_CACHE_DIR="$PWD/.work/cache/triton"
```

> **Chromium Unix-socket path limit:** On Linux, headless Chromium fails with `Socket path too long` (`SingletonSocket`) when `TMPDIR` resolves to a deep workspace path. When launching Playwright/Chromium from scripts, pass `TMPDIR: "/proc/${process.pid}/cwd/.work/tmp"` in the browser `env` while still keeping files physically inside `.work/tmp`.

### Remotion Studio service hygiene

1. Before starting Remotion Studio, check whether it is already running on the target port (either interactively or via a `systemd --user` unit):
   ```bash
   systemctl --user is-active <studio-service> || true
   curl -sS -o /dev/null -w '%{http_code}\n' http://127.0.0.1:<port>/<CompositionId>
   ```
2. If a Studio service is already live for a reviewer, **leave it running on that port**. Edit `src/` files and let hot-reload update the browser automatically.
3. Because Studio watches `public/`, always stage new/updated MP4 or PNG assets in a temporary directory under `.work/` and move them into `public/` atomically (`Path.replace()`), so Studio never reads a partially written file.
4. Only restart a `systemd --user` Studio unit (`systemctl --user restart <studio-service>`) if static assets or dependencies require a clean reload—and never kill it outright.
5. Before major structural re-edits of an already-working cut, snapshot `src/`, `scripts/`, `public/`, `review/`, and manifests into `.work/backup-<label>/` so the prior cut remains immediately recoverable.

---

## 2. Raw Footage Inventory & Selection

### Inventory and immutability baseline

1. Inspect **every** raw capture in `<raw-dir>` read-only with `ffprobe` and compute SHA-256 hashes immediately, saving the baseline to `review/sources.json` (keyed as `R1`, `R2`, …):
   ```bash
   ffprobe -v error -select_streams v:0 \
     -show_entries stream=codec_name,width,height,r_frame_rate,avg_frame_rate,start_time,duration,nb_frames \
     -of json "<raw.mp4>"
   ```
2. Preserve this `review/sources.json` baseline for the life of the project; `scripts/check.mjs --raw` uses it to prove no raw file was modified or renamed.

### Cover both final-result and non-theme workflow recordings

Do not limit the cut to repeated close-ups of the final output. Inspect **all** recordings and pull real moving full-screen clips from non-theme workflow footage wherever they substantiate the narration:

- **Cloud / dispatch / chat threads:** approval of the shared prompt, effort/config confirmation, live status polling, and final result summaries (e.g., Discord or console logs).
- **Routing & gateway dashboards:** live request routing, provider/quota distribution, streaming context maps (e.g., Magpie Routing).
- **Terminal / tmux / coding harness runs:** identical prompt verification across sessions, tmux pane switches showing parallel model execution, live OpenCode reasoning/edits, and completed run summaries.
- **System monitors:** live `htop` / resource refreshes demonstrating real execution on the testbench.
- **Shared reference inspection:** opening the source reference asset in the desktop file manager / viewer.
- **Final live previews:** full browser windows showing address bar/port, action buttons, camera orbits, and every required behavior.

### Attribution and honesty rules

- Attribute every subject/model strictly from verified run notes plus visible screen evidence (loopback port numbers in the URL bar, tmux window tabs, OpenCode model/effort status bars, highlighted final summary lines).
- Do not fabricate missing behaviors, mirror footage, or paint out native recording artifacts (such as mouse cursors or genuine web-preview frame stutter).
- Exclude accidental debug overlays (e.g., toggled skeleton helpers), blank loading flashes, and return-to-OBS frames.
- When showing in-progress workflow footage whose live token/cost counters are still climbing, never imply those mid-run numbers are final; clearly label any overlaid final benchmark metrics as completed-run totals.
- Prefer distinct recorded takes at `1.0×` native speed over repeating zoomed loops. Avoid overlapping source frame intervals across cuts unless a deliberate, labeled exception is documented.

### Real desktops and sensitive information

**Don't be afraid to show the user's real screen.** The user wants a grounded, authentic feeling on purpose, and reviews the final video before publishing.

- Keep real desktops, terminals, logs, chats, file paths, browser tabs, and account names in the picture. Don't cut, blur, cover, or avoid footage only because it looks private.
- Holding on a real desktop is fine when it helps the story, for example to show that a remote connection works.
- Cover or cut something only when the user asks.
- At handoff, list what is visible with timestamps, so the user can decide during the review. Put anything that gives access, such as keys, tokens, passwords, or invite codes, at the top of the list.

### Frame-accurate visual & motion screening

1. Extract lightweight browse frames (e.g., 4 fps at `640×360` into `.work/<reel-index>/`) and build timestamped contact sheets to scan every reel visually.
2. Run a frame-difference / transition scan across each reel to find exact pane switches, window transitions, loading flashes, and genuinely active motion windows:
   - Check luminance/pixel diffs across candidate ranges so every selected workflow clip actually moves on screen (scrolling, pane switching, routing counter updates, `htop` refresh, clicking/highlighting) rather than holding a static screenshot.
   - Check the first and last frames of every candidate clip to catch trailing browser-load flashes or sudden window switches.
   - Measure vertical positions of on-screen subjects and browser toolbars/action controls so subtitles and floating overlays avoid them.

---

## 3. Timeline, Audio, and Subtitle Anchoring

### Story order: hook and content first

- Open with a short hook: the most striking moment or the main question, in one line.
- Go straight into the real content, such as the result, the gameplay, or the comparison.
- Put the boring parts later: experiment settings, prompts, tools, model configuration, and how the test was run. Keep them short.
- If viewers need a setting early to understand what they see, use one short line or an on-screen tag, and leave the details for later.
- Plan this order in the script, before the voice is generated. If an approved script opens with the settings, suggest a new order instead of changing it silently.

### Exact master WAV clock

1. Copy the approved voice-over WAV byte-identically to `public/audio/<voice>.wav` and verify its SHA-256 hash matches `inputs/<voice>.wav`.
2. Probe exact sample count and sample rate:
   ```bash
   ffprobe -v error -show_entries stream=sample_rate,channels,duration_ts,duration -of default=noprint_wrappers=1 public/audio/<voice>.wav
   ```
3. Match the composition frame rate to the native screen-capture rate (typically `60 fps` for desktop OBS captures) and lock `durationInFrames` directly to the WAV sample count:
   ```ts
   const fps = 60;
   export const videoConfig = {
     id: '<CompositionId>',
     width: 1920,
     height: 1080,
     fps,
     durationInFrames: Math.ceil(durationTs * fps / sampleRate),
     voice: 'audio/<voice>.wav',
     srt: 'subtitles/<voice>.srt',
   } as const;
   ```
   Always round up (`Math.ceil`) so the end of the narration is never clipped.
4. Keep the approved WAV at `from={0}`. The optional avatar `<OffthreadVideo>` must always be `muted`. Extract screen MP4s silent (`-an`) unless their recorded sound is wanted (see "Recorded game sound" below).

### Per-line voice (when lines move to fit the picture)

Use this instead of one master WAV when each line has to land on a moment in its clip.

1. Copy the per-line files (`chunk_NNN.wav`) byte-identically to `public/audio/`. Don't trim them or change their speed.
2. Give each line a start time relative to its clip, and mount each one in its own `<Sequence>`:
   ```ts
   // `at` is in seconds from the start of the clip on the timeline. `lengths` holds the WAV durations.
   export const voices = timeline.flatMap((s) => s.voice.map((v) => ({
     file: `audio/chunk_${String(v.p).padStart(3, '0')}.wav`,
     from: s.from + Math.round(v.at * fps),
     frames: Math.ceil(lengths[v.p] * fps),
   })));
   ```
3. Set `durationInFrames` from the end of the timeline, not from a WAV.
4. Check that every line is used once, in order, that lines don't talk over each other, and that no line is cut off by the end of the video.

### Recorded game sound

Keep it when it adds to the scene, but the voice always comes first.

- Extract those clips with their audio instead of `-an`.
- Measure each clip's mean volume (`ffmpeg -i <clip> -af volumedetect -vn -f null -`) and bring them all to the same level.
- Turn the game sound down while the voice plays, with short ramps on both sides. About -23 dB in the gaps and -31 dB under the voice worked with a voice at about -15 dB.
- Mute it during freezes, and fade a few frames at each cut to avoid clicks.
- Transcribe the final mix to confirm every line is still clear, then have a person check the balance by ear.

### Subtitle sourcing, correction, and alignment

1. **Prefer worker SRT timings when generated from the identical WAV:**
   - Verify the remote worker's `speech.wav` SHA-256 matches the approved master WAV.
   - Copy `speech.srt` to `review/<run>.raw.srt` unchanged as the timing reference.
   - Copy to `public/subtitles/<voice>.srt` and correct ASR errors (model names, English technical terms, punctuation, Chinese homophones, spoken numbers) to match the approved script verbatim (mapping non-speech tags such as `[laughs]` consistently, e.g. `（笑）`, and stripping delivery instructions like `[自然]`).
   - Split overly long single cues at verified spoken phrase boundaries so subtitles stay concise and readable on 1–2 lines.
2. **Fallback when worker SRT is unavailable:**
   - Run local Whisper (e.g., `large-v3-turbo.pt` or `base.pt` from `~/.cache/whisper`) with `--language zh` (or the target language) and an `initial_prompt` containing all proper nouns, product names, and model names, then correct wording against the approved script.
   - Note: if Whisper word-timestamp alignment hits a Triton/Python AST mismatch on GPU, fall back to CPU DTW while keeping model inference on GPU.
3. **Verify alignment quantitatively (`review/alignment.json`):**
   - Scan 10 ms non-overlapping RMS energy windows on the master WAV to find quiet pauses (e.g., `< -39 dBFS` for `≥ 80 ms`) and verify cue starts land inside pauses or within ~100 ms of Whisper word onsets for interior splits.
4. **If voice lines were moved, move their subtitles too.** `speech.srt` is timed to `speech.wav`, so it no longer fits. Each cue starts at its line's start on the timeline plus the cue's time inside that line. Shift the SRT again whenever clips, freezes, or lines move.
5. **Render subtitles in Remotion:**
   - Parse `public/subtitles/<voice>.srt` with `@remotion/captions` `parseSrt`, guarded by `delayRender` / `continueRender` and `fetch(..., {cache: 'no-store'})`.
   - Use a half-open millisecond lookup: `ms >= item.startMs && ms < item.endMs` where `ms = (frame * 1000) / fps`.
   - Convert cue timestamps to timeline cut frames with a consistent helper:
     ```ts
     export const frameAt = (sec: number) =>
       sec === 0 ? 0 : Math.ceil(sec * videoConfig.fps - 1e-7);
     ```

### How to freeze a clip

Use a freeze (stop-frame) when the voice runs longer than its clip.

1. **Try moving things first.** Shift the voice line within the clip, or use more live footage. Freeze only for the time still missing.
2. **Pick the frame on purpose.** Good choices are the last calm frame before an action, so the action lands on its word when the clip resumes, or a screen that is already still (terminal, dialog, title), where the freeze barely shows. Avoid motion blur, flashes, and half-finished transitions.
3. **Keep it short.** Aim for under about 6 s. For longer gaps, split the freeze in two or add live footage.
4. **Split the clip into play → hold → play.** Resume on the frame right after the frozen one, so no footage is skipped or repeated:
   ```tsx
   // n = source frame to freeze, clipFps = the clip's own frame rate, fps = composition frame rate.
   // Aiming at the middle of the source frame keeps 29.97 fps clips off the neighbouring frame.
   const frozen = Math.floor(((n + 0.5) / clipFps) * fps);

   <Sequence durationInFrames={frozen + 1}>
     <OffthreadVideo src={src} />
   </Sequence>
   <Sequence from={frozen + 1} durationInFrames={holdFrames}>
     <Freeze frame={0}>
       <OffthreadVideo src={src} trimBefore={frozen} muted />
     </Freeze>
   </Sequence>
   <Sequence from={frozen + 1 + holdFrames} durationInFrames={clipFrames - frozen - 1}>
     <OffthreadVideo src={src} trimBefore={frozen + 1} />
   </Sequence>
   ```
   `clipFrames` is the clip length in composition frames. To freeze the last frame, use `n = nb_frames - 1` and leave out the final `<Sequence>`.
5. **Keep long freezes alive.** On gameplay or artwork, add a slow push-in (up to about 4%) and ease it back when the clip resumes. Leave text screens still.
6. **Check the result.** Look at the frames just before, during, and after each freeze, and confirm the action lands on the intended word.

### Avatar slot & subtitle safe zone

Reserve the configurable bottom-right avatar slot from day one in `src/video-config.ts`:

```ts
export const subtitleLayout = { bottom: 52, sideMargin: 254, fontSize: 48 };

// Place the finished avatar under public/. A null file disables the track.
export const avatar: {
  file: string | null;
  from: number;
  trim: number;
  length: number;
  size: number;
  right: number;
  bottom: number;
  position: string;
} = {
  file: null,
  from: 0,
  trim: 0,
  length: videoConfig.durationInFrames,
  size: 196,
  right: 38,
  bottom: 30,
  position: '50% 38%',
};
```

- Set `subtitleLayout.sideMargin` strictly greater than `avatar.right + avatar.size` (e.g., `38 + 196 + 20 = 254 px`) so centered subtitles always clear the bottom-right avatar circle with comfortable padding.
- Adjust subtitle vertical placement (`bottom`) per scene layout when raw captures contain bottom action toolbars, or align left on a closing scene if the centered subject reaches down to the toolbar.

---

## 4. Full-Canvas Raw-Frame & Overlay-Only Presentation Rules

Follow these visual rules for automated edits unless the user explicitly asks for a different visual treatment:

1. **Continuous edge-to-edge base layer (`1920 × 1080`):**
   - Every base shot is a full-canvas (`inset: 0`, `1920 × 1080`) raw desktop capture, or a clean full-canvas multi-panel grid of raw captures when comparing models/subjects side-by-side.
   - **Never** wrap raw footage in a decorative frame board, oversized padding, outer card margins, rounded outer borders that shrink the video, or a persistent title masthead/header bar.
   - Keep native browser bars, loopback ports, terminal panes, and UI controls visible so the footage reads immediately as an authentic live run.

2. **Floating, translucent overlays only:**
   - Render all editorial additions strictly as lightweight `position: absolute; pointer-events: none;` overlays directly on top of the raw video:
     - Compact model/subject identity badges (e.g., model name + effort mode, or final-pick callout).
     - Subtle workflow tags on non-preview clips (e.g., routing dashboard, harness prompt, system monitor).
     - Timed metric reveal overlays aligned to narration cue timestamps (`metricCues`), explicitly labeled as final run data when shown over in-progress terminals.
     - Compact floating time/cost comparison bar charts placed in open canvas space (e.g., upper-left away from centered subjects and bottom subtitles).
     - Optional small floating **source-reference** insets (e.g., turnaround views from the shared reference sheet) only during direct visual comparisons—never cropped thumbnails of generated subjects.
   - Use translucent dark glass (`rgba(12, 23, 32, 0.85)`) with crisp typography (`font-variant-numeric: tabular-nums`) and no heavy decorative borders.

3. **Legible subtitles over mixed light/dark captures:**
   - Pair bold white text with a subtle drop shadow (`text-shadow: 0 2px 4px rgba(0,0,0,0.5)`) and a compact dark translucent scrim (`rgba(6, 14, 21, 0.84)`) so captions remain readable over both dark terminals/Discord and bright 3D preview pages.

4. **Deterministic local fonts:**
   - Bundle CJK + Latin variable fonts as npm dependencies (e.g. `@fontsource-variable/noto-sans-sc`, `@fontsource-variable/manrope`) imported from `src/VideoWithSubtitles.tsx`, rather than relying on host system fonts.

---

## 5. Extraction, Manifest, and Automated Verification Pipeline

### Step A — Deterministic clip & still extraction (`scripts/prepare-media.py`)

The checks below assume one master WAV and silent clips. With per-line voice or recorded game sound, compare the duration with the end of the timeline, check each line's hash and start time, and expect an audio stream and unmuted video on the clips that keep their sound.

Drive extraction purely from `review/sources.json` and `src/media.json`:

- Verify each source MP4's SHA-256 before decoding.
- Reject accidental crops on moving desktop clips (`if 'out' in shot and 'crop' in shot: raise ValueError(...)`); allow `crop` only on still reference-artwork insets.
- Seek to a whole second (`seek = start_frame // fps`), then select exact decoded frames with:
  ```text
  trim=start_frame=<start % fps>:end_frame=<end - seek * fps>,setpts=PTS-STARTPTS,setsar=1
  ```
- Encode silent, scrub-friendly 60 fps clips:
  ```bash
  ffmpeg -v error -nostdin -y -threads 4 -ss <seek> -i "<raw.mp4>" \
    -map 0:v:0 -an -map_metadata -1 -vf "<filters>" -frames:v <count> \
    -c:v libx264 -preset veryfast -crf 13 -pix_fmt yuv420p -colorspace bt709 \
    -g 30 -movflags +faststart "<staged.mp4>"
  ```
- Stage inside a temp directory under `.work/` and atomically replace into `public/screen/<id>.mp4` (or `public/stills/<id>.png`).

### Step B — Source-to-extract conform & motion verification (`review/screen-conform.json`)

For every extracted MP4 in `public/screen/`, decode both the exact numbered source frames from `<raw-dir>` and the extracted file at `192 × 108` grayscale and assert:
- Decoded frame counts match identically.
- Worst-case per-frame mean absolute luminance difference is minimal (e.g., `< 1.3` out of 255).
- `changedFrames > 0` inside the main viewport (confirming genuine motion, not a frozen clip).

### Step C — Generated manifests (`npm run manifest`)

Generate both `MANIFEST.md` (human review) and `manifest.json` (machine-verifiable) directly from `src/video-config.ts`, `src/timeline.ts`, `src/media.json`, `review/sources.json`, and `public/subtitles/<voice>.srt`:
- Record zero-based `[inFrame, outFrame)` (inclusive start, exclusive end) as authoritative, plus formatted `MM:SS.mmm` timestamps.
- Document every source reel, hash, duration, and visible content.
- Document per-cut timeline range, overlapping SRT cue IDs, active overlays, local file, and exact **used** source interval (after `offset` trimming).
- Summarize total time/frames by category (`workflow`, `result`, `preview`) and list any genuine footage gaps or recording caveats honestly.

### Step D — Static, hash, and asset integrity check (`npm run check -- --raw`)

Run `tsc --noEmit && node scripts/check.mjs --raw` to assert:
1. Zero TypeScript errors.
2. Approved master WAV SHA-256, raw worker SRT SHA-256, corrected SRT SHA-256, and `durationInFrames === Math.ceil(duration_ts * fps / sample_rate)` all match.
3. Corrected SRT wording matches the approved transcript (ignoring bracketed stage cues), timings are strictly monotonic and within audio duration, and frame-boundary conversions are exact.
4. Verified benchmark/run metrics in `src/video-config.ts` match `inputs/<metrics>.md`, and every `metricCues` timestamp aligns to an SRT cue start.
5. `manifest.json` matches live `src/timeline.ts`, `src/video-config.ts`, and `src/media.json` (fail if stale).
6. Timeline covers `[0, durationInFrames)` with zero gaps, zero overruns, full-speed moving base clips (`rate === 1` unless an intentional labeled speed change is used), no unintended duplicate/overlapping source intervals, and coverage of every required reel and action.
7. Every file in `public/screen/` and `public/stills/` passes `ffprobe` (exactly 1 stream, `1920 × 1080` `h264` at `fps/1` with exact `nb_frames` and `start_time === 0` for videos; exact dimensions `png` for stills).
8. With `--raw`, every direct MP4 filename and SHA-256 in `<raw-dir>` matches `review/sources.json` (proving raw footage is untouched).
9. Verify zero broken relative Markdown links in `MANIFEST.md` and `README.md`.

### Step E — Automated Remotion Studio preview & playback check (`npm run preview:check`)

Run Playwright against the live Remotion Studio URL (`http://127.0.0.1:<port>/<CompositionId>`):

1. **Preview sync settings in Remotion components:**
   - Put `premountFor={24}` on picture `<Sequence>` elements so upcoming videos prebuffer before cuts.
   - Tighten Remotion's default preview drift tolerance using `acceptableTimeShiftInSeconds` (`0.075` on master `<Audio>`, `0.10` on screen `<OffthreadVideo>`, `0.08` on avatar `<OffthreadVideo>`), with `pauseWhenBuffering` enabled.

2. **Seek & layout clearance audit (`npm run preview:check` -> `review/preview.json`):**
   - Fail on any `pageerror` or `>= 400` response for `/static-*` or `.woff2` assets.
   - Fetch the served WAV inside the page and decode it via `OfflineAudioContext` to assert exact sample count and non-zero leading/trailing audio peaks.
   - Drive Studio's native Go-to-Frame shortcut (`g` -> frame number -> `Enter`) at the midpoint of every cut **plus** every boundary frame (`from - 1`, `from`, `insetEnd - 1`, `insetEnd`, caption start/end frames, `0`, and `durationInFrames - 1`).
   - At each checked frame, wait for `document.fonts.ready`, `audio.readyState >= 2 && !audio.seeking`, and all active `video`/`img` elements ready, then assert:
     - Active `data-frame` and `data-scene` match expected cut.
     - Active caption text exactly matches `parseSrt` output for `f * 1000 / fps`.
     - Master `<Audio>` is unmuted, `volume > 0`, and `|audio.currentTime - f / fps| < 0.055`.
     - Base `<video>` has native resolution `[1920, 1080]`, bounding rect `[0, 0, 1920, 1080]` in composition space (confirming full-canvas edge-to-edge rendering with zero frame-board shrinking), `muted === true`, and `|video.currentTime - desired| < 0.055`.
     - Expected stats/chart/reference overlays are mounted only when configured.
     - Geometric clearance: `avatarClearance >= 0` (no overlay or caption intersects the reserved bottom-right avatar rectangle) and `captionClearance >= 0` (captions never overlap floating overlays or known recorded UI control bars).
   - Capture composition screenshots per cut and build visual storyboard contact sheets (`review/storyboard-*.jpg`, `review/studio.png`) for human spot-checking.

3. **Full-length real-time playback audit (`npm run preview:check -- --play` -> `review/playback.json`):**
   - Seek to frame `0`, press `Space`, and sample `requestAnimationFrame` across the entire duration until the final frames.
   - Assert every cut, every extracted motion clip, and every unique caption renders during continuous real-time playback.
   - Compute median and p95 `|audio.currentTime - frame / fps|` across all sampled playback frames and assert p95 `< 0.15 s` (typically ~`20 ms` median / ~`70 ms` p95 with `acceptableTimeShiftInSeconds={0.075}`).

### Quick v1 checklist

For a first version made only for review, this shorter list is enough. Run Steps A–E in full for the final version.

1. Every clip and voice line is used, in order. The picture has no gaps, and no lines talk over each other.
2. Type checking passes, and stills from every clip show no overlay or subtitle covering something important.
3. The rendered file decodes without errors, with the expected size, frame rate, and duration.
4. Frames at each key moment show the action landing on its word.
5. A transcript of the final mix contains every line.
6. The handoff lists any sensitive information visible in the video, with timestamps.
7. The handoff says which full checks were skipped.

---

## 6. Final LongCat Avatar Attachment & Render Handoff

> **If voice lines were moved, don't use an avatar made from the original `speech.wav`.** It will be out of sync. Lock the edit first, then build a voice-only WAV of the full video length: silence, with each line at its start time and no game sound. Save it as `output.<run-id>/output/speech.wav` before running `gen.sh` for that run. `gen.sh` then skips TTS and makes the avatar from it, and the avatar starts at frame 0 as below. If the timing changes later, make the avatar again.

While editing proceeds in `<project-dir>`, LongCat generates the talking avatar asynchronously via `gen.sh` on `yetiarch` (typically `640 × 608` H.264 at `25 fps` with embedded AAC audio, concatenated into `<avatar-run-dir>/output/final_video.mp4`).

### 0. GPU cooldown pacing

- Pace the LongCat renders: after each rendered clip, wait about 20 minutes (`COOLDOWN=1200` seconds) before starting the next one so GPUs 0/1/3/4 cool down — aim for roughly 40 °C before the next piece starts.
- `gen.sh` stays unchanged. Pacing belongs in the run wrapper (e.g. `run.<name>/avatar_loop.sh` sets `COOLDOWN` and waits between pieces).
- Render only the avatar pieces the edit actually shows; a run that fails a check repeats only the missing piece.

### 1. Check completion read-only

```bash
ssh yetiarch 'ls -lh ~/Desktop/claw-video/output.<run-id>/output/final_video.mp4'
```

### 2. Copy into the Remotion project's `public/` directory

Leave the remote `output.<run-id>/` directory untouched:

```bash
mkdir -p public/avatar
scp yetiarch:~/Desktop/claw-video/output.<run-id>/output/final_video.mp4 public/avatar/<avatar-name>.mp4
```

Inspect its exact duration and stream parameters:

```bash
ffprobe -v error -show_entries stream=codec_type,codec_name,width,height,r_frame_rate,duration,nb_frames \
  -of default=noprint_wrappers=1 public/avatar/<avatar-name>.mp4
```

### 3. Enable the avatar track in `src/video-config.ts`

```ts
export const avatar = {
  file: 'avatar/<avatar-name>.mp4',
  from: 0,                               // timeline start frame (composition fps)
  trim: 0,                               // leading frames to trim (composition fps units)
  length: videoConfig.durationInFrames,  // or Math.floor(avatarDurationSec * videoConfig.fps) if shorter
  size: 196,                             // circular PiP diameter in output px
  right: 38,
  bottom: 30,
  position: '50% 38%',                   // CSS object-position framing the face inside the circle
};
```

- `VideoWithSubtitles.tsx` mounts `<OffthreadVideo muted ... />`, keeping the approved master WAV as the sole soundtrack while Remotion automatically resamples `25 fps` avatar video to the composition frame rate (`60 fps`).
- Confirm in Remotion Studio that the avatar face sits centered inside the circle and stays clear of subtitles and overlays.

### 4. Re-verify before final export

```bash
source .work/env
npm run manifest
npm run check -- --raw
npm run preview:check
npm run preview:check -- --play
```

### 5. Final render handoff (only when explicitly requested)

Once the reviewer signs off on the live Remotion Studio preview with the attached avatar, render the final deliverable explicitly from `<project-dir>`:

```bash
source .work/env
npx remotion render src/index.ts <CompositionId> output/<final-name>.mp4
```

- Keep `public/subtitles/<voice>.srt` alongside the hard-subbed MP4 if soft/selectable subtitles are also needed.
- Verify the rendered output with `ffprobe` (expected `1920 × 1080`, `60 fps`, exact duration matching the master WAV or the end of the timeline, stereo/mono audio stream present) before any external handoff or publication.
