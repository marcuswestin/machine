set shell := ["bash", "-eu", "-o", "pipefail", "-c"]

export PATH := "/run/current-system/sw/bin:/nix/var/nix/profiles/default/bin:/opt/homebrew/bin:/usr/local/bin:" + env_var_or_default("PATH", "")

REPO := justfile_directory()
HOST := env_var_or_default("MACHINE_HOST", "machine")
NIX_CMD := "nix --extra-experimental-features 'nix-command flakes'"

# Show the core workflow, or use `just help all` for every public recipe.
help scope="core":
    #!/usr/bin/env bash
    case {{ quote(scope) }} in
      core)
        cat <<'CORE'
    Core
    1. just one    → prep-review  Collect local inventory and app activity.
    2. just two    → review       Review decisions with Codex, fix and validate.
    3. just three  → sync         Apply the reviewed repo and selected removals.

    just update           Update packages and pins separately.
    just diff             Compare without editing.
    just check machine    Check this Mac's health.
    just help all         Show every command.
    CORE
        ;;
      all) just --list --unsorted ;;
      *) printf 'usage: just help [core|all]\n' >&2; exit 64 ;;
    esac

[private]
core: help

# Prepare the ignored local evidence for the CLI or desktop review.
[group('Core')]
prep-review:
    @bash "{{ REPO }}/scripts/prepare-review.sh"

# Start the interactive local review with Codex.
[group('Core')]
review:
    @exec codex --cd "{{ REPO }}" --sandbox workspace-write --ask-for-approval on-request "Read AGENTS.md and agents/skills/machine-sync/SKILL.md. Use the machine-sync skill to guide this review. Start with the read-only inventory and wait for my decisions."

# Collect a local app-activity summary without starting Codex or requesting sudo.
[group('Inspect')]
activity:
    @bun "{{ REPO }}/scripts/app-activity.ts"

[private]
alias one := prep-review
[private]
alias two := review
[private]
alias three := sync
[private]
alias agent := review

# Review the settings to apply and record selected removals without uninstalling.
[group('Core')]
review-out:
    @bun "{{ REPO }}/scripts/sync-review.ts" choose

# Apply the repo, then remove only reviewed items after a successful apply.
[group('Core')]
sync:
    @MACHINE_SYNC=1 bash "{{ REPO }}/scripts/settings-apply.sh"

# Apply repo settings to this Mac. Confirm app restarts first.
[group('Core')]
apply-to-machine mode="full":
    #!/usr/bin/env bash
    set -euo pipefail
    printf 'Starting apply-to-machine (%s). Checking the selected workflow...\n' {{ quote(mode) }}
    case {{ quote(mode) }} in
      full) bash "{{ REPO }}/scripts/settings-apply.sh" ;;
      dotfiles) MACHINE_APPLY_MODE=partial just _chezmoi-apply ;;
      *) printf 'usage: just apply-to-machine [full|dotfiles]\n' >&2; exit 64 ;;
    esac

# Apply repo declarations and write settings files without quitting or restarting apps.
[group('Configure')]
partial-apply-to-machine:
    @printf 'Starting partial-apply-to-machine: no apps will be quit or restarted.\n'
    @MACHINE_APPLY_MODE=partial just _apply-to-machine

# Import reviewed settings from this Mac. Scopes include thaw, web-apps and removals.
[group('Core')]
import-from-machine scope="all":
    @bash "{{ REPO }}/scripts/save-machine-settings.sh" {{ quote(scope) }}

# Create missing Safari web apps through the native Add to Dock sheet.
[group('Configure')]
setup-web-apps:
    @bun "{{ REPO }}/scripts/safari-web-apps.ts" apply

# Edit the menu bar wallpaper, or apply a preset once with value flags.
[group('Configure')]
[positional-arguments]
edit-menu-bar *args:
    @bash "{{ REPO }}/scripts/menu-bar/run.sh" "$@"

# Record a standalone app for manual setup or removal on all Macs.
[group('Configure')]
app action name:
    @case {{ quote(action) }} in track|retire) ;; *) echo "usage: just app track|retire NAME" >&2; exit 64 ;; esac
    @bun "{{ REPO }}/scripts/desktop-apps.ts" {{ quote(action) }} {{ quote(name) }}

# Compare this Mac with the repo. Use `just diff apps` or `just diff settings` to narrow it.
[group('Core')]
diff scope="all" inventory="tracked":
    #!/usr/bin/env bash
    set -euo pipefail
    case {{ quote(scope) }} in
      all) "{{ REPO }}/scripts/diff-tracked.sh" ;;
      settings) just _settings-check ;;
      apps) bun "{{ REPO }}/scripts/desktop-apps.ts" diff; just _prune-editor-extensions-diff ;;
      prune) just _prune-removals-diff ;;
      snapshot) just _snapshot-diff {{ quote(inventory) }} ;;
      *) printf 'usage: just diff [all|settings|apps|prune|snapshot [tracked|global]]\n' >&2; exit 64 ;;
    esac

# Check the repo and machine. Use `just check machine` for health only.
[group('Inspect')]
[positional-arguments]
check scope="all" *args:
    #!/usr/bin/env bash
    set -euo pipefail
    scope="$1"
    shift
    case "$scope" in
      repo)
        if (( $# != 0 )); then
          printf 'usage: just check [all|repo|machine [--json]]\n' >&2
          exit 64
        fi
        just _verify
        ;;
      machine) just _doctor "$@" ;;
      all)
        if (( $# != 0 )); then
          printf 'usage: just check [all|repo|machine [--json]]\n' >&2
          exit 64
        fi
        repo_status=0
        machine_status=0
        just _verify || repo_status=$?
        just _doctor || machine_status=$?
        if (( (repo_status != 0 && repo_status != 2) || (machine_status != 0 && machine_status != 2) )); then exit 1; fi
        if (( repo_status != 0 || machine_status != 0 )); then exit 2; fi
        ;;
      *) printf 'usage: just check [all|repo|machine [--json]]\n' >&2; exit 64 ;;
    esac

# Inspect timing readiness or quit declared optional startup utilities without restoring them.
[group('Inspect')]
[positional-arguments]
timing action="status" *args:
    @bun "{{ REPO }}/scripts/timing-machine.ts" "$@"

# Find unmanaged candidates, or capture an ignored local inventory snapshot.
[group('Inspect')]
discover scope="global" inventory="tracked":
    #!/usr/bin/env bash
    set -euo pipefail
    case {{ quote(scope) }} in
      global) "{{ REPO }}/scripts/discover-global.sh" ;;
      apps) bun "{{ REPO }}/scripts/app-settings-candidates.ts" ;;
      snapshot) "{{ REPO }}/scripts/import-inventory.sh" {{ quote(inventory) }} ;;
      *) printf 'usage: just discover [global|apps|snapshot [tracked|global]]\n' >&2; exit 64 ;;
    esac

# Refresh package pins, apply settings without restarts and update managed packages.
[group('Core')]
[positional-arguments]
update scope="all" *casks:
    #!/usr/bin/env bash
    set -euo pipefail
    scope="$1"
    shift
    case "$scope" in
      all)
        if (( $# != 0 )); then
          printf 'usage: just update [all|casks [cask...]]\n' >&2
          exit 64
        fi
        just _update-all
        ;;
      casks) just _upgrade "$@" ;;
      *) printf 'usage: just update [all|casks [cask...]]\n' >&2; exit 64 ;;
    esac

# Preview with `just prune plan`. Run `just prune` to review and confirm removals.
[group('Core')]
prune mode="prompt":
    #!/usr/bin/env bash
    set -euo pipefail
    candidates="$(just _prune-removals-diff)"
    if [[ -z "$candidates" ]]; then
      printf 'No prune candidates found.\n'
      exit 0
    fi
    printf '%s\n' "$candidates"
    case {{ quote(mode) }} in
      prompt)
        if [[ ! -t 0 ]]; then
          printf 'No interactive terminal; nothing was removed. Run just prune in a terminal to confirm.\n'
          exit 0
        fi
        printf 'Remove these packages, extensions and retired apps? Homebrew may quit affected apps. [y/N] '
        IFS= read -r answer || answer=""
        case "$answer" in
          y|Y|yes|YES|Yes) ;;
          *) printf 'Prune cancelled; nothing was removed.\n'; exit 0 ;;
        esac
        ;;
      plan)
        printf 'Preview only; nothing was removed.\n'
        exit 0
        ;;
      apply) ;;
      *) printf 'usage: just prune [prompt|plan|apply]\n' >&2; exit 64 ;;
    esac
    printf 'Removing the listed packages, extensions and retired apps...\n'
    bun "{{ REPO }}/scripts/desktop-apps.ts" apply
    just _prune-homebrew-apply
    just _prune-editor-extensions-apply

# Format changed files and check the repo before committing.
[group('Core')]
prepare:
    #!/usr/bin/env bash
    set -euo pipefail
    files=()
    while IFS= read -r -d '' path; do
      if [[ -f "$path" && ! -L "$path" ]]; then files+=("./$path"); fi
    done < <(git diff --name-only --diff-filter=ACMR -z HEAD; git ls-files -z --others --exclude-standard)
    if (( ${#files[@]} > 0 )); then
      dprint fmt --allow-no-files -- "${files[@]}"
    fi
    git diff --check HEAD
    bun "{{ REPO }}/scripts/sync-review.ts" validate
    taplo lint config/codex/config.toml
    bun test scripts/*.test.ts
    node --test extensions/machine-tools/*.test.js
    just check repo
    git --no-pager diff --stat HEAD
    git status --short
    git --no-pager diff HEAD -- modules/apps.nix config/desktop-apps.json config/safari-web-apps.json
    bun "{{ REPO }}/scripts/sync-review.ts" plan

# Format repo files with dprint.
[group('Develop')]
fmt:
    dprint fmt .

# Hidden compatibility names; new workflows use the grouped public recipes.
[private]
apply: apply-to-machine
[private]
apply-full: apply-to-machine
[private]
apply-settings: apply-full
[private]
settings-apply: apply-full
[private]
chezmoi-apply: _chezmoi-apply
[private]
save-machine-settings scope="all":
    @just import-from-machine {{ quote(scope) }}
[private]
diff-tracked: diff
[private]
prune-diff: _prune-removals-diff
[private]
doctor *args:
    @just _doctor {{ args }}
[private]
verify: _verify
[private]
upgrade *casks:
    @just _upgrade {{ casks }}
[private]
discover-global:
    @just discover global
[private]
discover-app-settings:
    @just discover apps
[private]
import-inventory scope="global":
    @just discover snapshot {{ quote(scope) }}
[private]
export-thaw source="":
    @bash "{{ REPO }}/scripts/export-thaw.sh" {{ quote(source) }}
[private]
settings-check: _settings-check
[private]
merge-in-settings *args:
    @bun "{{ REPO }}/scripts/repo-settings-import.ts" "{{ REPO }}" {{ args }}
[private]
git-auth: _git-auth

# Private implementation recipes.
_apply-to-machine: _check-macos
    @echo "Validating Codex configuration before making changes..."
    @bun "{{ REPO }}/scripts/codex-config-sync.ts" preflight
    @echo "Preparing sudo access for the machine apply..."
    @scripts/with-sudo-keepalive.sh just _apply

_chezmoi-apply:
    @echo "Checking the declared Handy model..."
    @bash "{{ REPO }}/scripts/setup-handy.sh" "{{ REPO }}"
    @echo "Applying managed dotfiles with chezmoi..."
    chezmoi apply --force --no-tty --source "{{ REPO }}/home"
    @echo "Docker settings import, export, and apply are disabled for now."
    @"{{ REPO }}/scripts/aerospace-reload-config.sh"

_settings-check:
    @bun "{{ REPO }}/scripts/safari-web-apps.ts" check
    @bun "{{ REPO }}/scripts/check-app-defaults.ts" "{{ HOST }}"
    @bun "{{ REPO }}/scripts/app-preferences.ts" check
    @bun "{{ REPO }}/scripts/repo-settings-import.ts" "{{ REPO }}" --diff
    @bash "{{ REPO }}/scripts/codexbar-settings-sync.sh" check
    @"{{ REPO }}/scripts/check-codex-config.sh" "{{ REPO }}"
    @bash "{{ REPO }}/scripts/thaw-profile-sync.sh" check
    @bash "{{ REPO }}/scripts/raycast-settings-sync.sh" "{{ REPO }}" check

_prune-removals-diff:
    @just _prune-homebrew-diff
    @just _prune-editor-extensions-diff
    @just _retired-apps

_retired-apps:
    @bun "{{ REPO }}/scripts/desktop-apps.ts" plan

_sync-removals:
    @bun "{{ REPO }}/scripts/sync-review.ts" validate
    @bun "{{ REPO }}/scripts/desktop-apps.ts" apply
    @scripts/editor-extensions.sh prune-selected
    @scripts/prune-homebrew.sh selected "{{ HOST }}"

_doctor *args:
    @bun "{{ REPO }}/scripts/doctor.ts" {{ args }}

_verify:
    dprint check .
    @"{{ REPO }}/scripts/check-vscode-family-symlinks.sh" "{{ REPO }}"
    {{ NIX_CMD }} flake check --show-trace

[positional-arguments]
_upgrade *casks: _check-macos
    @bash scripts/upgrade-homebrew-casks.sh "{{ HOST }}" "$@"

_update-all: _check-macos
    {{ NIX_CMD }} flake update nix-homebrew homebrew-cask homebrew-anomalyco-tap homebrew-nikitabobko-tap homebrew-steipete-tap
    @just partial-apply-to-machine
    @scripts/update-homebrew-apps.sh "{{ HOST }}"
    @just _upgrade
    @just _unquarantine-cask-apps

# Private recipes
#################

# Check the same macOS baseline as the single-file bootstrap, without applying.
_check-macos:
    @bash "{{ REPO }}/up.sh" --check-os

# Report enabled Login Items / background tasks outside startupApps + known prefixes.
_audit-login-items:
    @"{{ REPO }}/scripts/audit-login-items.sh" "{{ REPO }}"

# Report that native Raycast sync is paused during the Spotlight trial.
_raycast-settings-sync:
    @"{{ REPO }}/scripts/raycast-settings-sync.sh" "{{ REPO }}"

# Guide native Thaw import/apply when its saved profile changes; use force to repeat.
_thaw-profile-sync mode="apply":
    @bash "{{ REPO }}/scripts/thaw-profile-sync.sh" {{ quote(mode) }}

# Diff captured files under inventory-tracked/ or inventory-global/ vs current machine.
_snapshot-diff scope="global":
    @"{{ REPO }}/scripts/snapshot-diff.sh" "{{ scope }}"

# Write readable plist sidecars (default: inventory-global/defaults when no args).
_plist-sidecars *paths:
    @"{{ REPO }}/scripts/plist-sidecars.sh" {{ paths }}

# Explicit private override for a deliberate Raycast native import during the pause.
_raycast-import-force:
    @"{{ REPO }}/scripts/raycast-settings-sync.sh" "{{ REPO }}" force

# Apply
#####

_apply:
    #!/usr/bin/env bash
    set -euo pipefail
    printf 'Validating Codex configuration...\n'
    bun "{{ REPO }}/scripts/codex-config-sync.ts" preflight
    printf 'Checking which app settings will need a restart (this can take several seconds)...\n'
    pending="$(bun "{{ REPO }}/scripts/restart-plan.ts")"
    # The login LaunchAgent is loaded during the system switch. Defer it until
    # this apply has cleared quarantine and installed settings; apps are opened
    # explicitly at the end of _after-switch. The PID lets login ignore a stale
    # marker left by an interrupted/killed apply.
    startup_marker="$HOME/.local/state/machine/apply-in-progress"
    mkdir -p "$(dirname "$startup_marker")"
    printf '%s\n' "$$" > "$startup_marker"
    trap 'rm -f "$startup_marker"' EXIT
    printf 'Checking Apple Command Line Tools and available updates (this can take a while)...\n'
    bash "{{ REPO }}/scripts/setup-clt.sh"
    printf 'Applying the Nix system generation, macOS defaults, and Homebrew declarations...\n'
    printf 'Evaluation, downloads, and installation can take several minutes. Follow any sudo or macOS prompts.\n'
    just _system-switch
    printf 'System switch complete. Applying user files and app settings...\n'
    just _after-switch
    echo "Machine setup complete."
    if [[ "${MACHINE_APPLY_MODE:-partial}" != full && -n "$pending" ]]; then
      printf 'Settings files were written; these apps load them on their next restart:\n%s\n' "$pending"
      printf 'Restart them yourself, or run just apply-to-machine from Terminal.app when ready.\n'
    fi
    just _prune-check

# System switch
###############

# `darwin-rebuild switch` for this flake (nix-darwin system generation).
_system-switch host=HOST:
    sudo -H env "PATH=$PATH" {{ NIX_CMD }} run "{{ REPO }}#darwin-rebuild" -- switch --flake "{{ REPO }}#{{ host }}"

# After switch
##############

# Clear quarantine before settings reloads or app launches; apply settings before Xcode.
_after-switch:
    @echo "Clearing quarantine on declared apps..."
    @just _unquarantine-cask-apps
    @echo "Applying Codex and CodexBar settings..."
    @bun "{{ REPO }}/scripts/codex-config-sync.ts" apply
    @bash "{{ REPO }}/scripts/codexbar-settings-sync.sh" apply
    @echo "Applying or checking declared app preferences..."
    @if [[ "${MACHINE_APPLY_MODE:-partial}" == full ]]; then \
      bun "{{ REPO }}/scripts/app-preferences.ts" apply; \
    else \
      bun "{{ REPO }}/scripts/app-preferences.ts" apply-unless-running; \
    fi
    @just _chezmoi-apply
    @echo "Checking setup steps that may need native prompts..."
    @just _attention-required
    @echo "Ensuring declared code repositories are present..."
    @just _ensure-code-repos
    @echo "Installing editor extensions (may take a while)..."
    @just _install-editor-extensions
    @echo "Opening startup apps..."
    @just _launch-startup-apps
    @if [[ "${MACHINE_APPLY_MODE:-partial}" == full ]]; then \
      echo "Restoring the declared display layout..."; \
      just _display-layout-apply; \
    fi
    @echo "Applying the declared menu bar wallpaper to all connected displays..."
    @just edit-menu-bar --once
    @echo "Reloading AeroSpace configuration..."
    @"{{ REPO }}/scripts/aerospace-reload-config.sh"

_attention-required:
    @echo "Checking attention-required setup: Xcode/App Store, GitHub authentication, and Thaw profiles."
    @just _setup-xcode
    @just _git-auth
    @if [[ "${MACHINE_APPLY_MODE:-partial}" == full ]]; then \
      just _raycast-settings-sync; just _thaw-profile-sync; just setup-web-apps; \
    else \
      bun "{{ REPO }}/scripts/safari-web-apps.ts" check; \
      just _thaw-profile-sync check; bash "{{ REPO }}/scripts/raycast-settings-sync.sh" "{{ REPO }}" check; \
    fi
    @echo "Weather menu item: confirm System Settings > Menu Bar > Weather during the final visual check."

_git-auth:
    #!/usr/bin/env bash
    set -euo pipefail
    if ! gh auth status --hostname github.com >/dev/null 2>&1; then
      "{{ REPO }}/scripts/attention.sh" \
        "GitHub authentication needs attention" \
        "GitHub CLI is not authenticated; a browser login will open and Terminal will wait."
      gh auth login --hostname github.com --git-protocol https --web
    fi

_setup-xcode:
    @scripts/setup-xcode.sh

_ensure-code-repos:
    @scripts/ensure-code-repos.sh

_unquarantine-cask-apps:
    @scripts/unquarantine-cask-apps.sh "{{ REPO }}" "{{ HOST }}"

_install-editor-extensions:
    @scripts/editor-extensions.sh install

_launch-startup-apps:
    #!/usr/bin/env bash
    set -euo pipefail

    # Join startup app args with ASCII Unit Separator (0x1f, octal 037) so
    # spaces inside individual args survive TSV parsing.
    {{ NIX_CMD }} eval --json .#darwinConfigurations.{{ HOST }}.config.machine.startupApps \
      | jq -r '.[] | [.name, .appPath, .executable, (.args | join("\u001f"))] | @tsv' \
      | while IFS=$'\t' read -r name app_path executable args_joined; do
          [ -n "$name" ] || continue

          process_name="$(basename "$executable")"
          if pgrep -x "$process_name" >/dev/null 2>&1 \
            || pgrep -f "$executable" >/dev/null 2>&1; then
            printf '%s already running\n' "$name"
            continue
          fi

          if /usr/bin/open -gj "$app_path"; then
            continue
          fi

          # ASCII Unit Separator (0x1f, octal 037), matching the jq join above.
          IFS=$'\037' read -r -a args <<< "$args_joined"
          nohup "$executable" "${args[@]}" >/dev/null 2>&1 &
          continue
        done

# Prune
#######

_prune-check:
    @set +e; \
      output="$(just _prune-removals-diff 2>&1)"; \
      status="$?"; \
      set -e; \
      if [ "$status" -ne 0 ]; then \
        printf '\nPrune check failed:\n%s\n' "$output" >&2; \
      elif [ -n "$output" ]; then \
        printf '\nPrune candidates found:\n%s\n\nRun just prune to review and confirm removal.\n' "$output"; \
      else \
        printf '\nNo prune candidates found.\n'; \
      fi

_prune-homebrew-diff:
    @scripts/prune-homebrew.sh diff "{{ HOST }}"

_prune-homebrew-apply:
    @scripts/prune-homebrew.sh apply "{{ HOST }}"

_prune-editor-extensions-diff:
    @scripts/editor-extensions.sh prune-diff

_prune-editor-extensions-apply:
    @scripts/editor-extensions.sh prune-apply

_prune-dotfiles-diff:
    @chezmoi diff --source "{{ REPO }}/home" || true

_restart-plan:
    @bun "{{ REPO }}/scripts/restart-plan.ts"

# Display layout
##############

# Skip, rather than fail, when the captured displays or modes are not available
# right now (external display unplugged, or a laptop with a different panel).
_display-layout-apply:
    #!/usr/bin/env bash
    set -euo pipefail
    if mismatch="$(scripts/display-layout-attached.sh scripts/display-layout.sh)"; then
      scripts/display-layout.sh
    else
      printf 'Skipping the display layout: %s\n' "$mismatch"
    fi

_display-layout-capture file="scripts/display-layout.sh":
    #!/usr/bin/env bash
    set -euo pipefail

    # displayplacer's replay line uses persistent ids, which macOS can reassign when
    # external displays wake in a different order. Swap in each screen's serial id
    # ("s" + EDID serial) and emit one display argument per line.
    screens="$(displayplacer list | awk '
      /^Persistent screen id:/ { persistent = $4 }
      /^Serial screen id:/ { serial[persistent] = $4 }
      /^displayplacer "/ {
        n = split($0, parts, "\"")
        for (i = 2; i < n; i += 2) {
          arg = parts[i]
          id = substr(arg, 4, index(arg, " ") - 4)
          if (!(id in serial)) { print "No serial screen id for " id > "/dev/stderr"; exit 1 }
          sub("^id:" id, "id:" serial[id], arg)
          printf "  \"%s\"%s\n", arg, (i + 2 < n ? " \\" : "")
        }
        found = 1
        exit
      }
      END { if (!found) exit 1 }
    ')" || {
      printf 'No replayable display layout found. Connect and arrange the displays, then rerun this recipe.\n' >&2
      exit 1
    }

    # Avoid a leading-indented heredoc here; those spaces break the shebang line.
    printf '%s\n' '#!/usr/bin/env bash' 'set -euo pipefail' '' \
      '# Captured from the current macOS display arrangement with displayplacer.' \
      '# Serial screen ids are tied to the physical displays and are less sensitive to' \
      '# macOS persistent id changes when external displays wake in a different order.' \
      'exec displayplacer \' "$screens" > "{{ file }}"
    chmod +x "{{ file }}"
    printf 'Captured display layout in %s\n' "{{ file }}"

# Flake
#######

_update:
    {{ NIX_CMD }} flake update
