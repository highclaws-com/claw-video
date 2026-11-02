# Collecting material clips

Materials are the extra clips and images cut between the avatar clips: illustrations,
memes, animations and AI-generated shots that show or punctuate what is being said. This
is the general workflow for collecting them. No specific tool or service is required.

## 1. Understand the scenes

- Gather each scene's final avatar video and its subtitle file. If any are missing, ask for
  them or regenerate them instead of guessing.
- Use the subtitle timings, but check the wording against the original script, since
  automatic transcription often gets words wrong.
- Note the target format (resolution, frame rate, duration) so the materials can be cut in
  without conversion.
- Collect the reference images, such as the character avatars in `assets/` and any other
  people or objects the speech mentions.

## 2. Plan per line

- List the lines with their timestamps. For each one, write down what a viewer should see.
- Think about several angles: literal (illustrate it), humorous (exaggerate it or undercut
  it), and explanatory (diagram, steps, comparison).
- Aim for more than one alternative for each moment, so the editor has a choice.
- Look for running gags that can recur across scenes.
- Decide on the medium for each idea:
  - **Generated video:** for real motion, character interaction or spoken lines. This is the
    most expensive option and often limited by quota, so save it for the key moments.
  - **Generated image:** for rich illustrations. It can be animated afterwards with a slow
    pan or zoom.
  - **Code-generated clip:** for precise, repeatable visuals such as text, diagrams, counters,
    transitions and overlays.
  - **Static meme image:** for quick jokes and captions.

## 3. Produce

- Keep every material in the same format as the avatar clips. Use transparency for clips
  meant to be overlaid.
- Keep generated material raw, without baked-in text. Add subtitles or captions as a
  separate version.
- Keep the character's look the same everywhere by always giving the generator the same
  reference images.
- Save the prompt or source code next to each output, so it can be regenerated or varied
  later.
- Run long generation jobs one at a time in the background and check on them. Don't sit
  waiting on them.
- When a tool fails or hits its limit, fall back to another medium rather than leaving a
  moment uncovered.

## 4. Verify

- Look at every result, using a frame contact sheet or playback. Don't rely on the code or
  prompt that produced it.
- Check that each file decodes completely, since interrupted renders can look fine at first
  glance.
- For generated clips with speech, transcribe the audio and confirm the lines are what you
  intended.
- Check text: the font renders correctly, there are no missing glyphs (for example emoji),
  and the text is readable at the final size.
- Check cut-outs and composites for leftover background or missing parts.

## 5. Deliver

- Put everything under one output directory, grouped by kind (generated video, generated
  image, code clip, meme, sources, prompts).
- Name files by scene and subtitle index so they sort in timeline order.
- Write an index that maps each scene and timestamp to its line and to the candidate
  materials, marking the recommended pick and the alternatives.
- List what could not be produced and how to finish it later.

## 6. Clean up and respect access

- Only use the accounts, browsers and machines the user has approved. Never copy or export
  their credentials or browser data.
- Undo temporary changes when you are done: close tunnels, restore apps you restarted with
  special settings, and remove uploaded temporary files. Otherwise, tell the user what was
  left behind.
