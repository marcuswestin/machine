# Omi Bench

Follow the parent [AGENTS.md](../AGENTS.md). Run commands in [README.md](README.md) from repo root. Use install.sh for signed device builds. Keep device IDs, logs, recordings, model caches and provisioning files out of Git.

## Read first

- [ROADMAP.md](ROADMAP.md) separates agreed behavior from proposed thresholds and lists implementation checks. [README.md](README.md) describes the shipped build.
- Every agent, including subagents, appends one short line to [JOURNAL.md](JOURNAL.md) per completed work unit. Use local time from `date '+%Y-%m-%d %H:%M %Z'`, role, outcome and check or blocker. Append only. Re-read the tail before patching and retry concurrent edits. Keep private data out. The orchestrator verifies entries before handoff.

- App/OmiBench.swift owns navigation and the shared mic. App/PendantView.swift shows its status and controls imports. BLE/OmiBridge.swift owns CoreBluetooth, mute readback and transfer state. Inspect the pinned firmware and custody links in README before changing commands.
- BLE/Ring.swift validates framing. BLE/Spool.swift verifies durable packets. BLE/AutomaticCursor.swift tracks new audio by pendant and ring. Automatic sync must never advance the pendant read head. Preserve duplicates when uncertain.
- Storage/RecordingStore.swift and Publication.swift separate local saves from Drive copies. Never evict originals. Storage/Transcript.swift defines results.
- App/Processing.swift schedules work. App/Bench.swift runs engines in Models/Engines.swift. Keep inference local and capture independent. Voice enrollment needs separate consent. See Storage/VoiceVault.swift.

## Next checks

- Stress sustained speech and reconnects. Imports can lag. Check raw audio when recognition reports no speech. Verify background wake separately on hardware.
- Check Swedish, Latvian, overlap and long recordings against labeled clips. Treat coverage warnings and speaker matches as review prompts.
- Keep tap-to-toggle. Bluetooth confirmation took about a second in one test. Hold-to-record needs measured audio boundaries and a reliable stop if disconnected.
- Leave automatic reclamation, MOSS and Mac benchmarking deferred. No destructive history tests without explicit approval.
