# Configuration workflow

Run `just` or `just help` for all public commands. The Core group comes last.

1. `just a-prep-review` prepares ignored inventory and usage reports. It requests sudo
   for the system log query only. Use `just activity` for an unprivileged refresh.
2. `just b-review` starts an interactive Codex review using the [machine sync skill](../agents/skills/machine-sync/SKILL.md).
   In the desktop app, invoke `$machine-sync` in this checkout. Record approved
   changes and validation results in [the journal](machine-journal.md).
3. `just c-sync` applies the checked-out settings and selected removals. It
   requires an explicit Y before continuing with uncommitted changes.

The `up.sh` entrypoint asks for approval before updating the checkout or
applying settings. Type `y` to proceed. Enter declines changes. It pulls the
repo, installs the toolchain with a partial apply, then runs the guided sync.
Setup requests sudo at launch and refreshes the authorization during both
passes. After affected apps quit, sync checks the declared app defaults.
It repeats the system switch only if defaults differ or cannot be verified.
macOS may request authorization again if the timestamp expires or is revoked.
Sync builds the local Omi Bench companion,
applies selected removals and offers a separate review of remaining prune
candidates before verifying settings. Install manual apps such as Phosphor
separately.

In a terminal, `./up.sh` shows when each setup step starts and updates its
elapsed time once per second. Completed steps retain their duration. Prompts
and the final settings report stay visible. A failed step shows the last 20
lines and the path to its full output. Use `MACHINE_PROGRESS=0 ./up.sh` for
streaming command output.

Run only the steps you need. Commands that compare or validate state do not
apply settings. `just discover` writes only ignored local reports.

- `just apply-to-machine [full|dotfiles]`: repo → Mac. Full (the default) asks
  `[y/N]` before restarting affected apps, then guides native imports. Dotfiles
  limits the scope to chezmoi, Handy's pinned model, and AeroSpace reload.
- `just partial-apply-to-machine`: repo → Mac without quitting or restarting apps.
  It installs missing packages and writes all settings files it safely can.
- `just import-from-machine [all|apps|browser|codex|claude|thaw|raycast|files|web-apps|removals]`: Mac → repo.
  Interactively reviews portable values and writes only selected declarations.
  It never applies, stages, commits, or pushes.
- `just setup-web-apps`: create missing Safari web apps.
- `just diff [all|settings|apps|prune|snapshot [tracked|global]]`: read-only
  comparison. Snapshot compares an earlier ignored capture with this Mac.
- `just check [all|repo|machine]`: validate repo source and machine health.
  `just check machine --json` emits structured health results.
- `just review-out`: review the outgoing diff and record removal choices in `config/desktop-apps.json`.
- `just prepare`: format changed files, check decisions, run tests and show the proposed changes.
- `just sync`: apply the repo after confirmation. Only after a successful apply,
  remove reviewed packages, extensions, retired apps and data that are still present.
  Unselected items stay installed. Use `just update` separately for package upgrades.
- `just discover [global|apps|snapshot [tracked|global]]`: find unmanaged
  candidates or capture ignored local inventory for later review.
- `just update [all|casks [cask…]]`: update Homebrew pins and packages, or
  upgrade managed casks only.
- `just prune`: list undeclared Homebrew packages, editor extensions, retired apps and data, then
  ask whether to remove them (default: no). `just prune plan` only previews;
  `just prune apply` removes them explicitly without a prompt. Changed
  dotfiles are not prune candidates.

## App inventory and removals

Use `just diff apps` to see standalone apps to review, missing declared apps
and current removal candidates. Use `just app track NAME` for an app installed
manually. This records its name and bundle ID in `config/desktop-apps.json`
for future comparisons. For automatic installation, declare the matching
Homebrew cask in `modules/apps.nix` or import the Safari web app recipe.

Use the `ignore` list in `config/desktop-apps.json` for software managed outside
this repo. Ignored items stay out of import and prune decisions on either Mac.
Use `app.<bundle ID>`, `web.<Safari app name>`, `homebrew.formula.<name>`,
`homebrew.cask.<token>` or `editor.<publisher.extension>`. An editor entry
applies to both editors. Keep ignored items out of install and removal lists.

Record retired files and directories in `config/retirements.json` with an owner,
type and exact path relative to the home directory. Keep entries across releases
so machines that skip an update still receive the cleanup. Missing paths need
no action. A different file type or a symlink stops the removal.

Continue's extension is retired in both editors through `config/desktop-apps.json`.
After uninstalling it, sync moves its home directory, including sessions,
indexes and old configuration links, and its editor storage to Trash.
Review these paths with `just prune plan` before running `just c-sync`.

Use `just app retire NAME` to mark a standalone app for removal. If you already
uninstalled an app on the reference Mac, run `just import-from-machine removals`
there. Confirm each missing declaration you want to retire. Review and commit
the changes, then pull them on the other Mac and run `just prune plan`. Only
`just prune` with confirmation or explicit `just prune apply` performs removals.
macOS `trash` moves retired files, directories, standalone apps and Safari web apps to Trash. Homebrew and
the editors handle their own removals. Standalone app candidates require an
explicit retirement record, and Safari web apps must match the recorded URL.

## Apply and conflicts

Grok Build is the desktop editor formerly packaged as Cursor. The
`grok-build-app` cask provides the `cursor` launcher. Both versions use the
same Cursor preferences, extensions and macOS bundle identifier.

The Codex repo file `config/codex/config.toml` lists keys managed for the
**current user**. Apply merges declared values into regular, writable
`~/.codex/config.toml` while preserving unknown fields, local trust decisions,
hooks, and app-generated state. Differing managed values are overwritten from
the repo. Preflight validates configuration without modifying either file.
Use `just import-from-machine codex` to review and selectively promote Mac
values into the repo in a terminal.

`just apply-to-machine` plans affected app restarts, shows the plan, and asks
`[y/N]` (Enter or `n` exits without changes). It also guides Thaw import,
display layout, and native consent. Run it from Terminal.app if it needs to quit
your current terminal.

`just partial-apply-to-machine` never quits apps. It still writes changed
settings files; apps pick them up on their next start, and the command prints
which apps are pending. Claude Desktop preferences are written only while Claude
is not running, because Claude rewrites that file when it quits. The Thaw import
and display layout steps run only in the full apply.
Neither command reboots, prunes, upgrades, commits, or pushes.

Raycast uses Control-Space and Spotlight search uses Command-Space. The full
apply reserves the former from macOS input-source switching, restores the
latter, and relaunches Raycast when its saved hotkey differs. Native Raycast
export/import is paused for the Spotlight trial; the scripts print a reminder
instead of prompting for a Raycast backup or import. No Mac restart or separate
keyboard setting is required after a successful full apply. See
`config/raycast/README.md`.

If a detector cannot read a managed setting, it reports an unknown state or
stops the full pass. A recorded Thaw import confirms the user
completed the step; it does not prove live UI layout. macOS privacy and login
item consent remain native user actions. Docker settings import, export, and
apply are disabled for now; the commands print a notice and leave Docker
running with its settings unchanged.

## Import settings from this Mac

`just import-from-machine` displays existing worktree changes and reviews
declared Codex and Claude preferences and browser extensions one at a time.
Account, trust, session, and other local fields are excluded. Browser extension
review can preserve a missing declaration, remove it, or skip it; a missing
Chrome Web Store extension still needs native Chrome installation during a
full apply. The command can also guide a Thaw export. Use a scope
argument to review only one app.

If macOS blocks a browser profile during the combined import, that browser
review remains **UNVERIFIED** and the command continues to Thaw.
`just import-from-machine browser` still stops until the terminal has access;
neither path changes browser declarations based on an unreadable profile.

For native exports, choose Desktop in the save panel. Look for the fresh file
there first; if absent, check the folder shown in the panel and other likely
export folders, then ask where it was saved. Do not substitute an older file.
For Safari web apps, `just import-from-machine web-apps` previews names and
start URLs from your Applications folder. Review the list before saving it to
`config/safari-web-apps.json`. Full setup offers each missing app. For interactive
setup, run `just setup-web-apps`. The script opens Safari's Add to Dock sheet
when the terminal has Automation and Accessibility access. Confirm the name
and click Add. If Safari redirects or macOS denies access, use File > Add to
Dock on the intended page. The script checks the resulting name and URL.
Partial apply and `just diff settings` only report missing apps.

Run `just import-from-machine thaw` to open Thaw Settings. In Profiles, click
**… → Update from Menu Bar** next to **Ro Machine Current**, then **… → Export**.
Save `Ro Machine Current.json` on the Desktop and press Enter in the terminal.
The importer selects that profile by name. To import a file you already saved,
run `just export-thaw "$HOME/Desktop/Ro Machine Current.json"`. Thaw
exports include `menuBarLayout.itemOrder` and `itemSectionMap`, so the saved
profile records item order and which items are hidden or visible. The diff
checks whether this export was confirmed as applied on this Mac; it cannot
compare Thaw's current live layout to the file. Thaw 3.0.0-alpha.7 exposes
individual allowlisted settings through `thaw://`, but
not a complete profile or menu item order export/import, so the native profile
file is required for the full transfer.

Raycast native import/export is paused during the Spotlight trial.
`just import-from-machine raycast` prints a reminder and does not request an
export; full apply does not import one. The declared hotkey still comes from
`config/raycast/settings.json` through nix-darwin. See
`config/raycast/README.md` for the deferred native transfer procedure.

`just discover global` writes ignored candidate reports under
`inventory-global/discovery/` for unmanaged apps, defaults domains, preference
plists, launch items, fonts, system extensions, and shell snippets. It finds
candidate surfaces rather than proving which individual preference keys should
be tracked. `just discover apps` lists preference key names and config-file
paths for declared cask apps, omitting values and known sensitive files. Use
`just discover snapshot global` when readable defaults plists are needed for
manual key-level review. None of these commands promotes values into config;
review each candidate before declaring it.

Repo-backed symlinks already record edits directly in the repo. Review their
`git diff`; no copy is needed. For other live JSON/JSONC, the hidden expert
`merge-in-settings` recipe remains available for expert use. The `files` step
(part of the default `all` scope, or alone as `just import-from-machine files`) offers changed JSON/JSONC files
individually, shows the machine-only keys, and
asks for an explicit `yes` before writing each one. Repo values win for existing
keys; importing JSONC strips comments, and importing keybindings replaces the
whole array. Unreadable files and text-only configs remain for manual review.
Answering anything but `yes` leaves that file unimported. Review imported values
for private data before committing. Custom macOS defaults and unknown app
schemas require an explicit declaration edit.

`just discover snapshot tracked` or `just discover snapshot global` writes
ignored inventory files for human review; it does not import their contents
into managed configuration. After changing declarations, review `git diff`,
validate with `just check repo`, and apply on the intended Mac.
