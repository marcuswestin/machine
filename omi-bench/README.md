# Omi Bench

Native iPhone companion for Omi. Bluetooth capture, local transcription, speaker separation and optional iCloud Drive copies. No Omi account or remote inference. See [AGENTS.md](AGENTS.md) for code entry points and open work.

## Run from the machine repo

```sh
./omi-bench/install.sh             # Build, sign, install and launch
./omi-bench/install.sh test        # Host tests
bash omi-bench/Fixtures/smoke.sh   # Disposable simulator and synthetic audio
bash omi-bench/Fixtures/group-qa.sh # Group views, bounded playback and relaunch
```

Use full Xcode, jq, one Apple Development identity and an unlocked, trusted iPhone with iOS 26+ and Developer Mode. For multiple devices or teams set `DEVICE_ID` or `TEAM_ID`. Resolve provisioning in Xcode with the same team and iCloud container. Reinstall over the existing app. Deleting it can lose local-only audio.

## First recording

1. Select the pendant once or skip setup. Avoid another Omi client using Bluetooth. The top bar shows the pendant battery level. Tap the pendant icon to check charging and storage.
2. Tap the top-right mic or double-tap the connected pendant to toggle capture. The red icon pulses while enabled, with a steady tint under Reduce Motion. Gray with a slash means muted. Wait for the slash to confirm mute. It persists offline. A spinner or question mark means the state is uncertain. The pendant can keep recording after you close the app or stop imports.
   A confirmed mute gives one 500 ms buzz. Unmute gives two 300 ms buzzes. A single tap starts a stage sequence. Tap the top bar’s **1·2·3** or **ms** button to switch modes. The phone waits 100 ms after receiving the tap. In **1·2·3** mode it sends one, two or three 100 ms buzzes with at least 50 ms between them. In **ms** mode it sends one buzz lasting 100, 300 or 500 ms at stages 1, 2 or 3. Tap again within the response window in **Pendant** (two seconds by default) to advance. The timeline saves the final stage at the first tap’s time.
3. In **Pendant**, turn off automatic import for the test. With consent, enable the mic, check **Everyone has agreed to recording** and tap **Start disposable test**. Speak for 30 seconds and use **Play latest clip**. The test requests no history release. Alternatively use **… → Import audio**.
4. In **… → Models & automation**, download the models you want. Open a clip, select installed engines and tap **Run selected** to compare the same audio. **Transcribe saved recordings** queues missing runs with Parakeet. Inspect failures and retry those clips individually.
5. Optional **Import new audio automatically** skips the record being written at opt-in, even if the ring is empty. Disconnecting manually turns it off. Enable **Transcribe new pendant clips** separately for installed Parakeet. Keep the app open for predictable progress. iOS schedules background work opportunistically.

**Catch-up** reads up to 288 records per Bluetooth request and verifies each saved range. During a large backlog, the app also samples up to 36 recent records per pass. The latest capture time can be recent while older audio is still missing. Check **… → Processing status** for the pending count. The phone transcribes the newest eligible capture first, using the saved date when capture time is unknown. A new recording waits for the current job to finish.

**Background sync** uses Bluetooth connection events, iOS App Refresh and processing while charging. The app requests another check after at least 15 minutes, or 30 minutes in Low Power Mode. iOS chooses the actual times. A reconnect or an in-flight transfer can get a short window to save a batch. The pendant keeps recording between checks. To request a longer transfer, tap **… → Processing status → Import backlog** while the pendant is connected. iOS can continue this import after you leave the app. The target is the backlog at the time of the tap. If interrupted, automatic import resumes from verified progress.

**… → Processing status → Sync history** shows the latest 100 events. Refresh it to see scheduled wakes, saved clips, iCloud checks and verified releases. The saved record count includes the latest samples. Older history imports have a separate count. A release request becomes a verified release when the pendant confirms the new read position. The bounded local log survives relaunch.

**Free space after iCloud backup** is a separate choice under **Pendant**. It covers existing and future audio on the selected ring. During foreground imports, the phone checks the oldest records even with a backlog. It can fill a gap of up to 144 records while earlier uploads finish. It frees only a continuous stretch with verified local packets, decoded audio and matching uploaded iCloud files. **Sync history** shows the starting position of each request and the confirmed position after release. Automatic import alone leaves pendant audio in place. A full pendant can overwrite old audio.

**Transfer offline history can release audio from the pendant before iCloud sync.** Use only after a matched test and explicit approval for all history.

## Reading the library

**Current** opens first on a fresh install. On restart, the last tab opens while **Updating library** shows progress. Current displays its last saved transcript before timeline verification finishes. The app restores the last detail after checking its links, unless you already navigated elsewhere. **History** filters completed groups by **Conversations** or **Monologues**. **Legacy recordings** shows earlier recording-level analyses. **Search** links matches to their transcript or moment. **Recordings** shows the saved audio and full transcript versions.

Swipe right from the left edge, swipe left on a detail screen or tap the back arrow to return one screen in the current tab. The menu, pendant battery and mic share one control group on the right. The back arrow sits on the left.

History and Recordings show the latest activity first. Recordings groups rows by local day with a pinned date and a time on each row. History mixes the newest preview messages and moments in time order within each group. Search shows results after you type, ranked by match quality, then recency. While you read farther down, search updates wait until you return to the top. Full transcripts read in speaking order. Approximate times use the saved recording date and a segment offset.

Tap a speech bubble or playback button to play its audio. Tap it again to stop. The speaker label, duration and timestamp appear together. The first identified speaker appears on the right, the second on the left. Unattributed speech in a conversation appears in a centered gray bubble. Solo unattributed speech displays as **You** without changing the stored voice labels.

Conversations and Current open at the newest content unless a link targets a specific line or moment. Near the bottom, new messages and comments follow automatically. When reading older text, tap the down arrow to catch up. Tap **Current**, **History** or **Recordings** again to return to the newest entries on that tab.

The pendant icon shows a bolt while charging. The hourglass marks pending work. A waveform means earlier audio, a text bubble means transcription, two people mean speaker review, and sparkles mean a summary. A percentage beside an icon tracks the active transfer, transcription, speaker pass or summary. A short clip may finish in one step. An orange question mark flags uncertain capture order or timing. Tap a timestamp to open the recording. Consecutive clips with no recognized words share one playback control that plays them in order. **Retry summary** takes the next available model slot.

Search scans loaded transcripts and analyses locally. It ranks literal matches first, then word matches and spelling corrections. Words can appear in any order within a field or across two neighboring transcript lines. No separate search index is stored.

Hold the bottom-right glass button to record with the built-in iPhone mic. Its red icon and text turn white on a dark red background while held. The first press asks for permission. Hold again after granting access. Release to save. In a completed group the recording becomes a **Comment**. Elsewhere each hold starts a new **Monologue**. Parakeet transcribes both locally, independent of the pendant settings. Comments retain their own audio and transcript and follow the original audio through regrouping.

Use **… → Processing status** to see the pendant backlog, queued clips, open audio and failed transcriptions. Retry failed clips individually. Pull down on any tab to check for new audio and update the library.

Grouping reuses saved transcripts. The app checks voices across clips when Community-1 is installed. Current shows separate stretches of unresolved speech and pending audio. Gaps can fill in as older clips arrive. A confirmed mute can take time to close a group while the phone catches up. See [ROADMAP.md](ROADMAP.md) for evidence and limitations.

**Models & automation → Rebuild conversations and monologues** runs a fresh speaker pass on saved audio. The prior evidence stays active until the pass succeeds. Unchanged groups reuse their analyses. Run an engine again in a recording to add a transcript version.

## Privacy and storage

Original packets stay in local Application Support. Recordings and results publish by default to **iCloud Drive → Omi Recordings → YYYY-MM-DD → time · UUID**. Group revisions and analyses go under **Groups → revision UUID** and reference those recordings. Check **… → Storage & iCloud** for recording upload status or stop copies before capture. For a custom location, choose an iCloud folder named **Omi Recordings** or **machine**. Previously copied files remain. Automatic copies skip synthetic fixtures. Voice profiles and confirmed names stay local.

Animal names apply within one run. Tap a speaker to play a sample and request separate consent for voice memory. Confirm suggestions manually. **… → Remembered voices → Forget voice** removes a profile. Never use matches for authentication.

**Storage & iCloud → Restore missing recordings** imports verified audio, original packets and capture metadata from the selected folder. Existing local clips are skipped. The app retries unavailable downloads up to three times. If the provider is still downloading, retry after the files arrive. Use **Transcribe saved recordings** to process restored audio locally.

## Device QA

Run `./omi-bench/install.sh community-qa` for the three-way Community-1 comparison on saved audio. It uses an isolated in-memory pass and writes aggregate results to `Documents/community-qa.json`. The debug argument `--background-qa` exercises a single refresh on entering the background. Check `Documents/processing-qa.json` for pending requests, direct refresh completion and separate system wake counts.

```sh
bash omi-bench/Fixtures/ble-qa.sh self-test
bash omi-bench/Fixtures/ble-qa.sh trace
bash omi-bench/Fixtures/ble-qa.sh soak 180
python3 omi-bench/Fixtures/drive-qa.py --require-ring
```

Enable automatic import and use fresh consensual speech for the soak. Compare counters before and after. A polling-only pass checks connectivity. Check for saved windows, gaps, disconnects and failed transcripts. Drive verification uses the signed build’s default folder or `--folder`. Allow time for propagation. Test mute across reconnect and check the write count after buffered audio settles.

`install.sh model-qa` runs labeled local speech through installed models in an isolated temporary library. The numeric report is in `Documents/model-qa.json`. `install.sh trial` runs synthetic engine comparisons. `voice-trial` uses a temporary vault. **`qa-import` persistently enables automatic import and transcription** for testing with a remembered pendant. Use only with consent. Debug builds keep the foreground screen awake by default. Toggle in **…**.

## Sources and licenses

Protocol references at [BasedHardware/omi 91c8597](https://github.com/BasedHardware/omi/tree/91c8597a47ad3fd9087162ffb226ff19647c6578) include the [custody contract](https://github.com/BasedHardware/omi/blob/91c8597a47ad3fd9087162ffb226ff19647c6578/app/lib/services/wals/PENDANT_RING_CUSTODY.md), [ring parser](https://github.com/BasedHardware/omi/blob/91c8597a47ad3fd9087162ffb226ff19647c6578/app/lib/services/devices/ring_protocol.dart), [firmware](https://github.com/BasedHardware/omi/blob/91c8597a47ad3fd9087162ffb226ff19647c6578/omi/firmware/omi/src/lib/core/storage.c) and [Swift SDK](https://github.com/BasedHardware/omi/blob/91c8597a47ad3fd9087162ffb226ff19647c6578/sdks/swift/README.md). The implementation uses CoreBluetooth directly.

* [FluidAudio 0.18.8](https://github.com/FluidInference/FluidAudio/tree/7e73ea3099706a21cf06e478c4440d1e9cdd0830) (Apache 2.0) runs [NVIDIA Parakeet TDT 0.6B v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3) using [Fluid Inference's Core ML conversion](https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v3-coreml/tree/7dd20fe6b1797d35f5e3307e8b1732d9a178edfe), int8-v2. Its language list includes English, Swedish and Latvian. Code-switching quality requires listening tests. The conversion card metadata and upstream weights specify CC BY 4.0, while the card footer references Apache 2.0. Retain attribution and check before redistribution.

* Apple SpeechAnalyzer uses system speech assets, gated by device and locale support. The system provides no exact model revision here, so each run identifies the OS and locale.

* Both use the [offline Community-1 Core ML conversion](https://huggingface.co/FluidInference/speaker-diarization-coreml/tree/df2625ac79a7ac6b65ad868fee6d80f320da4232) from Fluid Inference, with pyannote, WeSpeaker and BUT Speech@FIT PLDA parameters. The specific Community-1 artifacts are [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). See bundled citations and scope in Licenses. The app assigns each timed unit to the speaker with most overlap. Simultaneous speech can be missed.

* [swift-opus](https://github.com/alta/swift-opus/tree/6f3cb6bd3ffed1fe5f06d00a962d5c191a50daf8) provides libopus. Third-party notices, including Based Hardware MIT and Opus BSD terms, ship in Licenses.
