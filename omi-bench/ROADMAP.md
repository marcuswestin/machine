# From recordings to conversations

Planned work. Today [Conversation.swift](Storage/Conversation.swift) wraps one recording and [Processing.swift](App/Processing.swift) analyzes each clip. A Bluetooth transfer boundary has no conversational meaning.

## Agreed experience

- **Recordings** keeps each saved clip and its full, versioned transcripts. Show actual transcript text, timing and playback. Show pending, no speech or failed states as appropriate. No summaries or tags here.
- **Current** shows one chronological transcript stream covering everything since the last confirmed boundary. Append new clips as they arrive, including pending rows. No summary, tags or assumed identity. A boundary moves the completed prefix into the appropriate archive. Keep the remaining suffix visible.
- **Conversations** lists completed exchanges with summaries. **Monologues** lists completed single-speaker stretches, including intermittent thoughts. Open either for the transcript and source audio. A conversation can interrupt a monologue. Keep later thoughts separate for now.

I suggest pinning Current above Conversations with a full-screen transcript on tap. Keep it visible even when only one voice is speaking. Add Monologues alongside Recordings and Conversations. Preserve Search and History access, the shared mic and existing controls.

## Processing plan

1. **Save and transcribe.** Keep the current durable clip size. With transcription enabled, enqueue each saved clip immediately. Persist every run and its offsets. Show text as soon as available. Separate local speaker turns when practical. Defer summaries, topics and voice matching. Capture and Drive publication must continue during inference.
2. **Build context.** On every new clip or result, cheaply update an ordered list of source ranges (recording ID, run ID, start and end offsets). Use pendant sequence within device and ring, then capture time where reliable. Preserve real pauses. Mark gaps, overlap and uncertain clocks. Never use transfer delays as silence. Exclude duplicates from playback without deleting originals.
3. **Refine speakers.** Start with a rolling five-minute audio window and one minute of overlap. Run joint diarization periodically and near candidate boundaries. Decode referenced audio on demand. Reconcile speakers through shared speech in the overlap. Keep ambiguous labels unknown. Clip-local animal names cannot identify returning people. Persistent recognition remains separately consented and optional.
4. **Decide and analyze.** Evaluate the current tail on new evidence and when an idle deadline expires, including after relaunch. Split at speech offsets even inside a clip. Persist stable group IDs, source ranges, kind, boundary evidence and revisions. Generate one summary and topics per completed revision. Link back to source audio. Reuse existing transcripts for backfill and preserve old analyses. Retry only missing or changed work.

## Proposed first heuristics

Treat these as testable defaults. Count speech using voice activity detection and speaker turns. A silent clip or failed transcript alone proves neither silence nor a boundary.

- **Dialogue** needs two credible speakers with an exchange, for example A–B–A with at least two seconds of speech per speaker. One brief uncertain interjection is weak evidence. Close after two minutes of verified inactivity. A sustained different exchange after a pause can split sooner. Topic changes alone stay within the conversation.
- **Monologue** needs one consistent speaker and no credible exchange. Allow up to ten minutes between intermittent remarks. When an exchange starts, split at its first turn, keeping the opening question with the reply. After dialogue, start a new monologue only with evidence of a break. A long answer alone stays in the dialogue.
- **Uncertain** speech stays in Current while more evidence arrives. At the deadline, keep inconclusive material available in Recordings for review without inventing a person or dialogue. A confirmed mute ends capture. A disconnect, backlog or missing audio requires reconciliation before inferring a pause.
- For a quiet pendant that emits no audio, require a fresh caught-up storage check and trustworthy elapsed capture time before closing on inactivity. Revisit affected ranges if late audio arrives. Never infer that the only voice is the owner.

## Implementation order and acceptance

1. Add range and revision storage plus deterministic replay tests. Backfill from saved clips without a pendant, duplicate rows or changes to source files.
2. Wire the incremental queue and Current. Test delayed and failed runs, restart, out-of-order delivery, mid-clip splits and a growing transcript without per-clip analysis.
3. Add speaker reconciliation, boundaries and completed views. Replay intermittent solo notes → dialogue → solo notes, a long answer, silence, mute, unresolved gaps and a topic change. Check summaries appear only after closure and playback seeks to the correct source.
4. Run [device QA](README.md#device-qa). Check import lag, battery, foreground and background recovery, and Drive copies. Compare predicted boundaries with human labels. Document unsupported cases. Defer cross-interruption grouping, semantic boundary models and permanent audio concatenation.
