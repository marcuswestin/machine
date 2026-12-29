# From recordings to conversations

## Working library

- **Navigation** starts in Current, then History, Search and Recordings. [Library location](Storage/LibraryLocation.swift) restores the selected tab, search and valid paths after loading the library. [Library controls](App/LibraryBar.swift) group the menu, pendant battery and mute on the right. Detail screens have Back on the left. [Phone capture](App/PhoneCapture.swift) uses the iPhone microphone while held. Release creates a monologue or adds a comment to the open group. [Comment links](Storage/Comments.swift) use the midpoint of the original group audio to survive replay.
- [Processing status](App/ProcessingStatus.swift) shows verified pending pendant records, local transcription progress, Current explanations and clip retries. [History and Search](Storage/BrowseIndex.swift) use source dates and bounded playback. Search opens the matching line or moment.
- **Recordings** keeps the original audio, packet receipts, capture metadata and complete transcript versions. Pending, no speech and failure states are visible. The first successful run in newest-first order supplies the preview. [Session](App/Session.swift) supports manual comparisons and voice consent.
- **Current** shows separate open stretches in capture order. The preview follows the newest stretch. Missing or pending audio can separate stretches until replay fills the gap. Unsequenced imports keep their own rows. **Conversations** and **Monologues** show completed groups. [Group views](App/GroupViews.swift) link to the source clip, line or moment. Confirmed names apply only to their original evidence. New recordings and Current have no summaries or topics.
- **Processing** uses a single model queue and independent capture, library refresh and publication. [WorkQueue](Storage/WorkQueue.swift) chooses the newest eligible capture for each transcription, including during backfill. [Processing](App/Processing.swift) reuses transcripts and runs [local analysis](Models/Analysis.swift) once per completed revision.
- **Replay** starts with [verified ranges](Storage/Timeline.swift) and [speaker windows](Audio/SpeakerWindows.swift). [GroupStore](Storage/GroupStore.swift) preserves prior revisions and analyses. [Restore](Storage/Restore.swift) imports missing source recordings from the configured backup. Rebuild checks audio again and switches to fresh evidence after inference succeeds. Keep source files and explicit voice choices. Version derived caches independently when their schema changes.

## Experimental defaults

[BoundaryDetector](Storage/BoundaryDetector.swift) evaluates voice activity, exchanges and pauses. These thresholds are hypotheses. Bluetooth transfers have no conversational meaning.

- **Dialogue** needs two credible speakers with an exchange, for example A–B–A with at least two seconds of speech per speaker. One brief uncertain interjection is weak evidence. Close after two minutes of verified inactivity. When speech resumes, split at a verified 30-second pause, or an eight-second pause after five minutes of dialogue. Topic changes alone stay within the conversation.
- **Monologue** needs one consistent speaker and no credible exchange. Allow up to ten minutes between intermittent remarks. When an exchange starts, split at its first turn, keeping the opening question with the reply. After dialogue, start a new monologue only with evidence of a break. A long answer alone stays in the dialogue.
- **Uncertain** speech stays in Current while more evidence arrives. A confirmed mute or verified inactivity can close a reviewed stretch. Pending or failed transcription at the head stays visible. A disconnect, backlog or missing audio requires reconciliation before inferring a pause.
- For a quiet pendant that emits no audio, require a fresh caught-up storage check and trustworthy elapsed capture time before closing on inactivity. Revisit affected ranges if late audio arrives. Never infer that the only voice is the owner.

[CaptureMonitor](BLE/CaptureMonitor.swift) requires matching caught-up observations of the automatic import cursor. Unclocked audio can use observed idle time on a stable head. The local diarizer uses five-minute windows with one minute of overlap. Speaker reconciliation requires shared solo speech and bidirectional agreement.

## Speaker and analysis experiments

Keep recognition fixed and replay the same locally labeled audio for each candidate. Include one voice changing tone, distinct voices, short replies, overlap, background noise and speakers crossing a window boundary. Map speaker labels once per continuous session. Track [diarization error](https://pyannote.github.io/pyannote-metrics/reference.html#pyannote.metrics.diarization.DiarizationErrorRate) including overlap, missed replies, wrong speaker assignments, false conversations, identity switches, processing time and battery use.

1. **Community-1 tuning.** Test a 0.25 s minimum turn against 1 s, then a 5% active fraction against 20%. Vary one setting at a time. A short reply may still lack enough clean speech to establish a new speaker. Check [configuration](https://github.com/FluidInference/FluidAudio/blob/7e73ea3099706a21cf06e478c4440d1e9cdd0830/Sources/FluidAudio/Diarizer/Offline/Core/OfflineDiarizerTypes.swift) and [reconstruction](https://github.com/FluidInference/FluidAudio/blob/7e73ea3099706a21cf06e478c4440d1e9cdd0830/Sources/FluidAudio/Diarizer/Offline/Utils/OfflineReconstruction.swift) in the pinned checkout.
2. **[Nemotron 3](https://huggingface.co/FluidInference/nemotron-3-diarization-coreml).** Test the eight-speaker Core ML model with 10 ms output intervals. Carry speaker state across contiguous transfers and measure short replies and identity switches.
3. **[Sortformer](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/Diarization/Sortformer.md).** Compare the four-speaker streaming model on two-person exchanges. Measure the delay before a stable label and test how it handles a fifth voice.
4. **[LS-EEND](https://huggingface.co/FluidInference/ls-eend-coreml).** Test its 8 kHz input on noisy pendant audio and overlapping speech. Measure missed speech and simultaneous speaker accuracy separately.

Check [word attribution](Models/Engines.swift) against a version that leaves near ties unassigned. Count wrong labels alongside unknowns. For [analysis](Models/Analysis.swift), ask for supporting lines for each summary claim and check whether the cited audio supports it. Score missed decisions and unsupported claims separately from moment timing.

## Evidence and limits

- [Community-1 comparison](Models/CommunityTrial.swift) on the iPhone used 20 minutes of saved audio in 14 windows, covering 195 lines, 85 short lines of 0.25–2 s and all eight candidate short replies. The sample prioritized short replies. Existing per-recording labels are proxies, so added coverage cannot establish identity accuracy.

| Setting          | Assigned short lines | Assigned lines | Separated replies | Model time |
| ---------------- | -------------------: | -------------: | ----------------: | ---------: |
| Current 1 s, 20% |                35/85 |        119/195 |               5/8 |     23.7 s |
| 0.25 s, 20%      |                50/85 |        135/195 |               5/8 |     23.8 s |
| 1 s, 5%          |                38/85 |        122/195 |               6/8 |     25.6 s |

The shorter minimum added 15 short-line labels and lost none. Neither variant changed the speaker relationship of any of the 63 already assigned adjacent pairs. The 5% setting separated one additional reply. Keep the production settings pending labeled checks of the new assignments.

- [Background work](App/Processing.swift) separates a short import and iCloud handoff from charging-only model processing. [Bluetooth restoration](BLE/OmiBridge.swift) handles real connection events. The pinned firmware has no passive notification when a new recording is ready. [Backup verification](BLE/BackedUpPrefix.swift) and [release authorization](BLE/ReleaseAuthorization.swift) require matching device and ring, a contiguous verified prefix and explicit opt-in. Test real upload and wake behavior separately from host fixtures.

- The signed iPhone build read 118 real recordings plus three synthetic trials. A rebuild replayed 15 windows. Three active groups survived relaunch with local summaries. Drive copies and group links were checked separately. [Simulator QA](Fixtures/group-qa.sh) exercises the four tabs, details, linked comments, processing status, playback and relaunch with seeded text and turn evidence.
- An empty host library restored all 118 Drive recordings. The first run needed another pass for 117 downloads. The app now retries unavailable downloads up to three times. A fresh run verified 144 ranges and skipped all 118 existing recordings on both repeats.
- After the Current fix, the muted phone showed two open ranges instead of 86. All 121 recordings and the same three analyzed groups were available after relaunch.
- A performed A–B–A test by one person arrived behind a backlog. Both recognizers and the joint model heard one speaker. The test joined an earlier conversation and its summary omitted the short exchange. Replaying the audio fixed a word split across a timestamp pause. These results cannot establish accuracy on distinct voices.
- The [labeled device trial](App/ModelQA.swift) used seven locally rendered clips with simulated capture times. It recovered solo → exchange → solo, with the opening cut 31 ms early and all recognized words preserved. Each main group received a summary, topics and a playable moment. The 0.65-second reply was unidentified. Four seconds of simultaneous speech yielded 3.97 seconds of overlap and no attributed voice. Swedish had two word edits in 17 words. No local Latvian voice was available.
- Older runs lack word timing. Cuts between groups inside one such segment approximate word positions. Untimed files and live transfers lack reliable ring positions. Short replies, overlap, missed speech, clock changes and unresolved gaps can leave material in Current or change earlier groups.
- After about two minutes on the Home Screen, the same process resumed polling with the mic muted and all three groups intact. The storage head stayed unchanged. This checks foreground recovery. iOS background processing with incoming audio and battery impact remain unmeasured.
- On December 27, replay split the open timeline into separate stretches. A foreground transfer continued for 360 records after the app entered the background. Adaptive reads of up to 288 records averaged about 50 records per second over 87 seconds, up from about 28 over 57 seconds. These are short device samples. Verify the user-started continued task and sustained battery use separately.
- On December 28, [sync history](Storage/SyncLog.swift) confirmed both scheduled requests were pending and a background handoff saved 180 records on the signed phone. Check for system wakes after suspension and compare the pending count across a full night. The firmware sends live marks during active streaming. A passive ring import needs a connection event or a scheduled wake. See [Apple’s Bluetooth guidance](https://developer.apple.com/forums/thread/773500) and [Omi’s live mark contract](https://github.com/BasedHardware/omi/blob/91c8597a47ad3fd9087162ffb226ff19647c6578/app/lib/services/wals/PENDANT_RING_CUSTODY.md#L104-L119).
- Measure labeled two-person exchanges and long sustained capture on hardware. Test Swedish and Latvian. Defer semantic boundaries, joining thoughts across interruptions and permanent concatenation.
- December 28 device check. [Continuous cleanup](BLE/OmiBridge.swift) advanced the read position from 865,508 to 865,616 in three confirmed steps during a backlog. All three releases matched the iPhone receipts and Mac iCloud copies. Measure sustained release speed against incoming audio and verify background execution separately.
- December 28 device check. The Mac worker published transcripts to iCloud, the phone imported them and direct Wi-Fi handoffs completed. The iPhone owns the pendant. Keep analysis feature choices deferred until transcription recovers reliably from interruptions.

## Transcription experiments

- Keep [Parakeet v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3) and [Community-1](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/Diarization/GettingStarted.md) as the offline baseline. Score English first, then Swedish and Latvian. Compare short replies, missed speech, overlapping speakers and word timing on the same labeled recordings.
- Compare [Sortformer](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/Diarization/Sortformer.md) for live speaker turns. Test [SpeakerManager](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/Diarization/SpeakerManager.md) for opt-in identity across sessions. Track false matches and leave ambiguous voices unassigned.
- Test a small [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx/blob/master/README.md) keyword list against finalized transcript rules and [streaming Parakeet](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/ASR/GettingStarted.md). Measure accidental activations, missed commands and response time on live audio. A delayed pendant import can support retrospective analysis. Immediate actions need a live input.

## Pendant tap stages

The app currently saves the final stage and first tap time. The intended actions are

1. **Run an action.** Interpret a spoken request, such as a Siri action or sending a text.
2. **Bookmark.** Mark the moment for later review.
3. **End the conversation and add context.** Close the conversation at the marker. Attach the following dictation to that conversation as a personal note, including who was present, details to remember and interpretations that the transcript alone misses. Keep it separate from the participants’ dialogue.
4. **Start important dictation.** Capture a standalone note marked as important.

Store interpretations separately from raw markers. Allow a new mapping to apply to future taps or to reprocess selected historical taps. Reprocessing can update notes and conversation boundaries. Only a live request can trigger an external action.
