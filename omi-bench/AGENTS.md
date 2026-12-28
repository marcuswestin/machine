# Omi Bench

Follow the parent [AGENTS.md](../AGENTS.md). Run commands in [README.md](README.md) from repo root. Use install.sh for signed device builds. Keep device IDs, logs, recordings, model caches and provisioning files out of Git.

Recompile and relaunch Omi Bench on the paired iPhone with `./install.sh` as soon as each working implementation increment is ready. Check that the new process starts and that automatic imports resume when enabled.

When feedback concerns a shared UI pattern, check the other screens that use it and apply the same behavior there. Keep previews newest first and full transcripts in speaking order. Verify both in the simulator. Keep synthetic/automated playback tests silent by default; never play test speech through the Mac speakers unless Ro explicitly requests an audible check.

## Read first

- [ROADMAP.md](ROADMAP.md) separates agreed behavior from proposed thresholds and lists implementation checks. [README.md](README.md) describes the shipped build.
- Omi firmware lives in [BasedHardware/omi](https://github.com/BasedHardware/omi) under `omi/firmware`. [Ro’s backup fork](https://github.com/marcuswestin/omi) contains the [CV1 3.0.26 source commit](https://github.com/marcuswestin/omi/tree/23c002fef0b5513b5d29e345dcf91c7c4102ee91/omi/firmware). Use the installed version’s [upstream release](https://github.com/BasedHardware/omi/releases/tag/Omi_CV1_v3.0.26) for signed firmware images. The fork backs up source. CV1 prevents downgrades over Bluetooth.
- Every agent, including subagents, appends one short line to [JOURNAL.md](JOURNAL.md) per completed work unit. Use local time from `date '+%Y-%m-%d %H:%M %Z'`, role, outcome and check or blocker. Append only. Re-read the tail before patching and retry concurrent edits. Keep private data out. The orchestrator verifies entries before handoff.

- App/OmiBench.swift owns navigation and the shared mic. App/PendantView.swift shows its status and controls imports. BLE/OmiBridge.swift owns CoreBluetooth, mute readback and transfer state. Inspect the pinned firmware and custody links in README before changing commands.
- BLE/Ring.swift validates framing. BLE/Spool.swift verifies durable packets. BLE/AutomaticCursor.swift tracks new audio by pendant and ring. Only explicit release approval and a verified iCloud-backed prefix may advance the head during automatic import. Preserve duplicates when uncertain.
- Storage/RecordingStore.swift and Publication.swift separate local saves from Drive copies. Never evict originals. Storage/Transcript.swift defines results.
- App/Processing.swift schedules work. App/Bench.swift runs engines in Models/Engines.swift. Keep inference local and capture independent. Voice enrollment needs separate consent. See Storage/VoiceVault.swift.

## Next checks

- Stress sustained speech and reconnects. Imports can lag. Check raw audio when recognition reports no speech. Verify background wake separately on hardware.
- Check Swedish, Latvian, overlap and long recordings against labeled clips. Treat coverage warnings and speaker matches as review prompts.
- Keep tap-to-toggle. Bluetooth confirmation took about a second in one test. Hold-to-record needs measured audio boundaries and a reliable stop if disconnected.
- Leave MOSS and Mac benchmarking deferred. No destructive history tests without explicit approval.
