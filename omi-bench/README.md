# Omi Bench

Native iPhone companion for Omi. Bluetooth capture, local transcription, speaker separation and optional iCloud Drive copies. No Omi account or remote inference. See [AGENTS.md](AGENTS.md) for code entry points and open work.

## Run from the machine repo

```sh
./omi-bench/install.sh             # Build, sign, install and launch
./omi-bench/install.sh test        # Host tests
bash omi-bench/Fixtures/smoke.sh   # Disposable simulator and synthetic audio
```

Use full Xcode, jq, one Apple Development identity and an unlocked, trusted iPhone with iOS 26+ and Developer Mode. For multiple devices or teams set `DEVICE_ID` or `TEAM_ID`. Resolve provisioning in Xcode with the same team and iCloud container. Reinstall over the existing app. Deleting it can lose local-only audio.

## First recording

1. Select the pendant once or skip setup. Avoid another Omi client using Bluetooth. Check battery, charging and storage under **… → Pendant**.
2. Tap the bottom-right mic to toggle pendant capture. Red means enabled, gray with a slash means muted. Wait for the slash to confirm mute. It persists offline. A spinner or question mark means the state is uncertain. The pendant can keep recording after you close the app or stop imports.
3. In **… → Pendant**, turn off automatic import for the test. With consent, enable the mic, check **Everyone has agreed to recording** and tap **Start disposable test**. Speak for 30 seconds and use **Play latest clip**. The test requests no history release. Alternatively use **… → Import audio**.
4. In **… → Models & automation**, download the models you want. Open a clip, select installed engines and tap **Run selected** to compare the same audio. Listen to the ending, language switches and speaker transitions. History and topic tags use local analysis when available. Search scans saved transcripts.
5. Optional **Import new audio automatically** skips the record being written at opt-in, even if the ring is empty. Disconnecting manually turns it off. Enable **Transcribe new pendant clips** separately for installed Parakeet. Keep the app open for predictable progress. iOS schedules background work opportunistically.

**Transfer offline history can release audio from the pendant before iCloud sync.** Use only after a matched test and explicit approval for all history. Automatic import never releases records. A full pendant can overwrite old audio.

## Privacy and storage

Original packets stay in local Application Support. Completed recordings and results publish by default to **iCloud Drive → Omi Recordings → YYYY-MM-DD → time · UUID**. Check **… → Storage & iCloud** for upload status or stop copies before capture. For a custom location, choose an iCloud folder named **Omi Recordings** or **machine**. Previously copied files remain. Automatic copies skip synthetic fixtures. Voice profiles stay local.

Animal names apply within one run. Tap a speaker to play a sample and request separate consent for voice memory. Confirm suggestions manually. **… → Remembered voices → Forget voice** removes a profile. Never use matches for authentication.

## Device QA

```sh
bash omi-bench/Fixtures/ble-qa.sh self-test
bash omi-bench/Fixtures/ble-qa.sh trace
bash omi-bench/Fixtures/ble-qa.sh soak 180
python3 omi-bench/Fixtures/drive-qa.py --require-ring
```

Enable automatic import and use fresh consensual speech for the soak. Compare counters before and after. A polling-only pass checks connectivity. Check for saved windows, gaps, disconnects and failed transcripts. Drive verification uses the signed build’s default folder or `--folder`. Allow time for propagation. Test mute across reconnect and check the write count after buffered audio settles.

`install.sh trial` runs synthetic phone comparisons. `voice-trial` uses a temporary vault. **`qa-import` persistently enables automatic import and transcription** for testing with a remembered pendant. Use only with consent. Debug builds keep the foreground screen awake by default. Toggle in **…**.

## Sources and licenses

Protocol references at [BasedHardware/omi 91c8597](https://github.com/BasedHardware/omi/tree/91c8597a47ad3fd9087162ffb226ff19647c6578) include the [custody contract](https://github.com/BasedHardware/omi/blob/91c8597a47ad3fd9087162ffb226ff19647c6578/app/lib/services/wals/PENDANT_RING_CUSTODY.md), [ring parser](https://github.com/BasedHardware/omi/blob/91c8597a47ad3fd9087162ffb226ff19647c6578/app/lib/services/devices/ring_protocol.dart), [firmware](https://github.com/BasedHardware/omi/blob/91c8597a47ad3fd9087162ffb226ff19647c6578/omi/firmware/omi/src/lib/core/storage.c) and [Swift SDK](https://github.com/BasedHardware/omi/blob/91c8597a47ad3fd9087162ffb226ff19647c6578/sdks/swift/README.md). The implementation uses CoreBluetooth directly.

* [FluidAudio 0.18.8](https://github.com/FluidInference/FluidAudio/tree/7e73ea3099706a21cf06e478c4440d1e9cdd0830) (Apache 2.0) runs [NVIDIA Parakeet TDT 0.6B v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3) using [Fluid Inference's Core ML conversion](https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v3-coreml/tree/7dd20fe6b1797d35f5e3307e8b1732d9a178edfe), int8-v2. Its language list includes English, Swedish and Latvian. Code-switching quality requires listening tests. The conversion card metadata and upstream weights specify CC BY 4.0, while the card footer references Apache 2.0. Retain attribution and check before redistribution.

* Apple SpeechAnalyzer uses system speech assets, gated by device and locale support. The system provides no exact model revision here, so each run identifies the OS and locale.

* Both use the [offline Community-1 Core ML conversion](https://huggingface.co/FluidInference/speaker-diarization-coreml/tree/df2625ac79a7ac6b65ad868fee6d80f320da4232) from Fluid Inference, with pyannote, WeSpeaker and BUT Speech@FIT PLDA parameters. The specific Community-1 artifacts are [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). See bundled citations and scope in Licenses. The app assigns each timed unit to the speaker with most overlap. Simultaneous speech can be missed.

* [swift-opus](https://github.com/alta/swift-opus/tree/6f3cb6bd3ffed1fe5f06d00a962d5c191a50daf8) provides libopus. Third-party notices, including Based Hardware MIT and Opus BSD terms, ship in Licenses.
