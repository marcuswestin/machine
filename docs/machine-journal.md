# Machine review journal

Record the date, approved changes and reasons, deferred decisions and validation
results for each review. Keep raw inventories and usage data local.

## 2026-12-28

- Adopted a three-step workflow for collecting evidence, reviewing decisions
  with Codex and applying the resulting checkout from Terminal.
- Kept package upgrades separate. Sync requires an explicit Y on a dirty
  checkout and targets only approved removals.
- Verified the local inventory and both decision previews. No removal was
  approved. Browser extension access remained unverified.

## 2026-12-29

- Kept Phosphor, Omi Bench, RoSites, pipx and Codex Audio for dictation.
  Recorded retirement of the Omi desktop app. Kept the existing VLC,
  Transmission, WhatsApp, Minecraft, Modrinth and Grok Bot casks.
- Imported portable Phosphor, Transmission and Minecraft preferences.
  Verified the desktop Thaw export matches the saved profile.
- Built and verified the Mac companion in a temporary installation.
  Confirmed Apple Developer and verified its Mac App Store declaration
  in the evaluated Nix configuration. Dev Tao Org remains undecided.
- Passed all 54 tests and repository checks. Only Omi is selected for
  removal. The active and selected Nix generations differ, and six cask
  receipts are missing. Browser extensions and Docker remain unverified.
  Full sync awaits review.
- Matched the live Cursor CLI settings and retired Continue from both
  editors. Excluded Tao Lang's Dev Tao Org from installation and pruning.
  The selected removals on this Mac are Omi Computer and Continue in VS Code.
- Updated bootstrap to run guided sync, install the local Omi Bench
  companion and review remaining prune candidates before verification.

## 2026-12-31

- Completed full sync, verified the Thaw profile and installed Omi Bench.
  Removed Continue from the editors and moved its retired data and Omi
  Computer to Trash. The final prune preview was empty.
- Fixed Homebrew activation and pinned Tart's new tap. All 42 Brewfile
  entries were satisfied. Machine health reported zero failures and one
  Time Machine warning. Docker settings remain unverified.
- Added timed setup steps and default-no prompts. Tested reuse of the
  first system switch in an isolated run with matching and changed defaults.
