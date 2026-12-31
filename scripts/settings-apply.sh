#!/usr/bin/env bash
# Guided repo -> Mac apply. All system mutation still uses the owning private apply recipe.
set -euo pipefail
repo_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
source "${repo_dir}/scripts/settings-prompt.sh"
cd "$repo_dir"

if [[ "${MACHINE_SYNC:-}" == 1 ]]; then
  changes="$(git status --porcelain=v1 --untracked-files=all | awk '
    /^\?\?/ { untracked++; next }
    substr($0, 1, 1) != " " { staged++ }
    substr($0, 2, 1) != " " { unstaged++ }
    END {
      if (NR) printf "%d files changed (%d staged, %d unstaged, %d untracked).", NR, staged, unstaged, untracked
    }
  ')"
  if [[ -n "$changes" ]]; then
    printf '%s\n' "$changes"
    printf 'Run full sync using the local files, including uncommitted changes? [y/N] '
    IFS= read -r answer || answer=""
    if [[ "$answer" != y && "$answer" != Y ]]; then
      printf 'Full sync cancelled.\n'
      exit 0
    fi
  fi
fi

# The full pass closes only apps with a saved setting that currently differs.
partial_hint='To apply without quitting or restarting any apps, run: just partial-apply-to-machine'
printf '%s\n' "$partial_hint"
bash scripts/step.sh "Check Codex before restarting apps" bun "${repo_dir}/scripts/codex-config-sync.ts" preflight
printf 'Preparing the app restart plan (this can take several seconds)...\n'
plan="$(MACHINE_RESTART_STRICT=1 just _restart-plan)"
printf 'Docker settings import, export, and apply are disabled for now.\n'
restart_apps=()
removals=""
if [[ "${MACHINE_SYNC:-}" == 1 ]]; then
  removals="$(bun scripts/sync-review.ts plan)"
fi
if [[ "${MACHINE_BOOTSTRAP:-}" == 1 ]]; then
  plan="${plan:+$plan$'\n'}OmiBenchMac"
fi
if [[ -n "$plan" ]]; then
  while IFS= read -r app; do
    if [[ "$app" == Docker ]]; then continue; fi
    restart_apps+=("$app")
  done <<< "$plan"
fi
if { [[ "${TERM_PROGRAM:-}" == iTerm.app ]] && [[ " $plan " == *"iTerm"* ]]; } \
  || { [[ "${TERM_PROGRAM:-}" == Codex || "${TERM_PROGRAM:-}" == ChatGPT ]] && [[ " $plan " == *"ChatGPT"* ]]; }; then
  printf 'Run just apply-to-machine from Terminal.app; this terminal may close during app restart.\n' >&2
  printf '%s\n' "$partial_hint" >&2
  exit 2
fi

confirm_status=0
confirm_prompt "Full sync will apply system defaults, packages, dotfiles and editor extensions.
${MACHINE_BOOTSTRAP:+It will also build Omi Bench and review any remaining prune candidates.}

Apps to restart if running
${plan:-None}

Save work in these apps first. Use Terminal.app if your current terminal is listed.
If you use Thaw, export your current profile to Desktop before continuing.
${removals:+
Remove after successful setup
$removals}
" "Apply settings and restart the listed apps?" || confirm_status=$?
if (( confirm_status == 2 )); then
  printf 'Nothing was applied or quit. %s\n' "$partial_hint"
  exit 0
fi
(( confirm_status == 0 )) || exit 1

app_running() {
  local app="$1" state
  if [[ "$app" == OmiBenchMac ]]; then
    pgrep -x OmiBenchMac >/dev/null
    return
  fi
  if [[ "$app" == "Grok Build" ]]; then
    state="$(osascript -e 'application id "com.todesktop.230313mzl4w4u92" is running')" || {
      printf 'Could not check whether Grok Build is running.\n' >&2
      exit 1
    }
    [[ "$state" == true ]]
    return
  fi
  # -a: macOS pgrep otherwise skips its ancestors, missing Claude when run from Claude Code.
  if [[ "$app" == Claude ]] && pgrep -a -f '^/Applications/Claude[.]app/Contents/MacOS/Claude( |$)' >/dev/null; then
    return 0
  fi
  state="$(osascript -e 'on run argv' -e 'set appName to item 1 of argv' -e 'if application appName is running then return "running"' -e 'return "stopped"' -e 'end run' "$app")" || {
    printf 'Could not check whether %s is running.\n' "$app" >&2
    exit 1
  }
  [[ "$state" == running ]]
}

quit_app() {
  local app="$1" attempt limit=20
  [[ "$app" == Docker ]] && limit=60
  printf 'Quitting %s...\n' "$app"
  if [[ "$app" == "Grok Build" ]]; then
    osascript -e 'tell application id "com.todesktop.230313mzl4w4u92" to quit'
  else
    osascript -e 'on run argv' -e 'set appName to item 1 of argv' -e 'tell application appName to quit' -e 'end run' "$app"
  fi
  for (( attempt = 1; attempt <= limit; attempt++ )); do
    if ! app_running "$app"; then
      return 0
    fi
    if (( attempt == limit )); then
      printf '%s did not quit; close it and rerun just apply-to-machine.\n' "$app" >&2
      return 1
    fi
    sleep 1
  done
}

restore_app() {
  if [[ "$1" == "Grok Build" ]]; then
    open -gj -b com.todesktop.230313mzl4w4u92
  else
    open -gj -a "$1"
  fi
}

previously_running=()
for app in "${restart_apps[@]}"; do
  if app_running "$app"; then
    previously_running+=("$app")
    quit_app "$app"
  fi
done

# Native imports retain their content hashes; only the acknowledgement UI changes.
export MACHINE_SETTINGS_INTERACTIVE=1 MACHINE_APPLY_MODE=full
apply_settings() {
  just _apply-to-machine || return
  if [[ "${MACHINE_BOOTSTRAP:-}" == 1 ]]; then
    bash scripts/step.sh "Build and install Omi Bench" just setup-omi-bench
  fi
}
if ! apply_settings; then
  printf '\nApply stopped. The failed step above remains incomplete.\n' >&2
  for app in "${previously_running[@]}"; do
    printf 'Restoring %s in the background...\n' "$app"
    restore_app "$app"
  done
  printf 'Resolve the reported issue, then rerun the same setup command.\n' >&2
  printf 'Approve any native permission or import prompts through macOS; no consent is bypassed.\n' >&2
  exit 1
fi

for app in "${previously_running[@]}"; do
  if ! app_running "$app"; then
    printf 'Restoring %s in the background...\n' "$app"
    restore_app "$app"
  fi
done
if [[ -n "$removals" ]]; then
  if [[ "$(bun scripts/sync-review.ts plan)" != "$removals" ]]; then
    printf 'Removal candidates changed. Review them again with just review-out.\n' >&2
    exit 1
  fi
  bash scripts/step.sh "Remove reviewed apps, extensions and data" just _sync-removals
fi
if [[ "${MACHINE_BOOTSTRAP:-}" == 1 ]]; then
  just prune
fi
bash scripts/step.sh --report "Check saved settings" just diff settings
settings_prompt "Verify the visible result

Check the settings above and resolve any DIFF, MISSING or UNVERIFIED items.
Docker sync is paused. If a mismatch remains, press Ctrl-C to stop.
Full checklist
docs/reviews/2026-09-27-settings-acceptance.md"

printf '\nFull sync complete. Visual checks confirmed.\n'
