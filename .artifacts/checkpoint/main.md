# Omi Bench review on main

First recorded review, 2026-12-28. Scope is `omi-bench/` only. The [code-review skill](../../agents/skills/code-review/SKILL.md) was saved separately. This review covered the full app range, including the initial implementation and the roadmap commit.

- Baseline (fork point with `origin/main`) `0173a66ffd183867cc3289759d77a4cbd5c2c2c3`
- Reviewed target and last reviewed commit for this scope `9a70e98c1d0eaadf83727355e2a44b1eeda3ed8c`
- Reviewed working tree at that target, 118 files including 32 modified, 51 untracked and zero staged. SHA-256 of the sorted file-hash manifest `861fdeb4e21c108938d7702c5b326faf0b947a1e63ec73e024c000b7dee4239a`. Tracked diff SHA-256 `c125bc25489fd14f914578115bd11de0d3e22f749638e064419a5575576e5117`.
- The only subsequent app change was five appended [journal entries](../../omi-bench/JOURNAL.md). The manifest including those entries is `7beb7515284d24bafc2381ee6a3d5cafcfd62cef71e83d128222b4c7b6155a55`. Compare committed content with the reviewed snapshot before advancing the marker.

Recreate the working tree fingerprint from the repo root.

```sh
git ls-files -co --exclude-standard -- omi-bench | LC_ALL=C sort | xargs shasum -a 256 | shasum -a 256
```

## Open findings

1. **High · An interrupted automatic import can duplicate audio.** [Spool.swift](../../omi-bench/BLE/Spool.swift#L83) commits individual windows before saving the cursor at the end of a batch. [Startup recovery](../../omi-bench/BLE/OmiBridge.swift#L303) renders unfinished sessions while [the next pass](../../omi-bench/BLE/OmiBridge.swift#L986) starts a new UUID from the old cursor. [ClipInbox](../../omi-bench/App/PendantView.swift#L10) imports by session UUID. A temporary BenchCore replay persisted cursor 16, committed records 16–51, then reopened the spool before saving cursor 52. Recovery and the subsequent read produced two distinct recordings with identical first receipts. This can duplicate timeline content and exports. Reconcile the verified contiguous receipt chain for the same device and ring before the next read, preserving opt-in and sampled-window boundaries. Test interruption after each window and immediately before cursor persistence. Saving the cursor more often alone leaves a smaller interruption window.
2. **Low · Obsolete gesture tests cover a path the app no longer calls.** [PendantBookmark.swift](../../omi-bench/Storage/PendantBookmark.swift#L5) still defines a release filter and notification initializer used only in [PendantBookmarkTests](../../omi-bench/Tests/PendantBookmarkTests.swift#L17). [Live handling](../../omi-bench/BLE/OmiBridge.swift#L2192) ignores release packets and uses staged taps. Retain the legacy gesture values for decoding. Move the tests to the live classifier and remove the unused helpers. Cover tap, trailing release, double-tap and both feedback modes through the same entry point.

## Coverage and reconciliation

Three independent read-only reviews covered BLE, import, custody, restore and publication, audio, processing, models and grouping, and UI, navigation, playback and phone input. Integration checked their shared contracts, tests, fixtures, configuration, documentation, assets and notices against the repository instructions. The host package separates BLE, audio and storage from iOS-specific UI and model dependencies. Keep that boundary. The 2,295-line Bluetooth bridge and 1,006-line processor both contain scheduling and diagnostics. When changing these areas, consider extracting the pulse scheduler and background task coordination into separately testable units. No general reorganization is needed for the next slice.

Two reports were closed after checking callers. [Moment rows](../../omi-bench/App/GroupViews.swift#L511) sort original indices and use the same IDs as [the index](../../omi-bench/Storage/BrowseIndex.swift#L229). [Model QA](../../omi-bench/App/ModelQA.swift#L167) generates new Parakeet runs in an isolated library and [alignment](../../omi-bench/Models/Engines.swift#L339) supplies timed units. Legacy untimed transcripts are outside that trial.

## Verification and remaining work

The reviewed build passed 195 host tests, 11 BLE fixture checks, property-list lint and diff whitespace checks. Signed relaunch resumed automatic imports. The isolated dark-mode simulator showed the stage toggle checked after relaunch. The synthetic restart reproduced the open finding. Physical interruption, iCloud provider behavior, background scheduling and the feel of duration-mode feedback remain unverified in this review. Recheck fixes and subsequent edits against the recorded snapshot. Review findings remain open pending implementation.

## Machine setup review on main

First recorded machine setup review, 2026-12-31. The scope excludes `omi-bench/`.
The baseline was the fork point with `origin/main`, `3889a98c164f49c1b4aebad03aef38b2cd433bb2`.
The last reviewed machine setup commit is `83e7b87f86f43e478e116026ae17f66948376971`.
The committed diff matches the reviewed snapshot of 24 tracked changes and
three new files. The tracked binary diff SHA-256 was
`f279453427847ac2529c698eb9d98e1287178d05b313a77cd8c5f3b492e723fc`.

Independent review covered Homebrew and Tart, wallpaper confirmation,
retirements, setup prompts, timers and sudo handling. The live sync completed
with an empty prune plan. The machine check reported zero failures and one
Time Machine warning. All 56 tests passed. The repository formatter still
flags `omi-bench/Fixtures/period-review.ts`. Docker permissions prevented
verification of its paused settings sync.

The live run requested sudo again during its second Nix switch. An isolated
run verified one initial authorization and one switch with matching defaults,
and a second switch when defaults drifted. A live run of the revised path
remains pending. macOS can request authorization again if the timestamp expires.
