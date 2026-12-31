# Machine

Declarative macOS setup for my machines.

## Set up a new machine

Run as the declared macOS user (`ro`), without `sudo`; the script asks for sudo
when needed:

```sh
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/marcuswestin/machine/main/up.sh)"
```

Rerun the same command to refresh an existing Mac. Type `y` to start setup.
Enter declines changes. The script pulls the latest
`main` with a fast-forward, installs missing packages, applies settings and
builds Omi Bench. The guided sync shows approved removals and prompts separately
for any remaining prune candidates. Use `just update` for package upgrades.
Run `bash scripts/up-local.sh` to use the current checkout without pulling.

## Daily use

```sh
just help                      # All public workflows, with Core last
just a-prep-review             # Collect the local inventory and app activity
just b-review                  # Review decisions with Codex
just c-sync                    # Apply the reviewed settings and approved removals
just prepare                   # Format changed files and validate the repo
just diff                      # Compare declared state with this Mac (read-only)
just apply-to-machine          # Apply the repo to this Mac; asks before restarting apps
just partial-apply-to-machine  # Apply without quitting or restarting apps
just import-from-machine       # Review settings changed in app UIs and promote them into the repo
just update                    # Update pinned taps and installed packages
just prune plan                # Preview removals
just prune                     # Review and confirm removals
just check                     # Validate the repo and this Mac's health (read-only)
```

See [configuration commands](docs/configuration-workflow.md) for details.
See [keyboard shortcuts](docs/keyboard-shortcuts.md) for the central shortcut index.

### Menu bar wallpaper

Run `just edit-menu-bar` on the Mac to tune the gradient interactively. The
editor starts at `#373737` to `#000000` with a 90-pixel strip. Full and partial
machine apply (including bootstrap and `just update`) set that same preset
without opening the editor. It applies to every connected display in the current
desktop session, with an image sized for each display.

```sh
just edit-menu-bar --once                            # Restore the machine preset
just edit-menu-bar --top 404040 --bottom 000000 --height 95
```

Any value flag applies once; omitted values use the machine preset. Interactive
edits change the current wallpaper, not the repo preset. Each apply uses fresh
timestamped PNGs and keeps any older images still referenced by macOS.
