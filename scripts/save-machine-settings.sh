#!/usr/bin/env bash
# Guided Mac -> repo promotion of portable settings. No apply or restart here.
set -euo pipefail
repo_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_dir"
scope="${1:-all}"
case "$scope" in
  all|apps|browser|codex|claude|thaw|raycast|files|web-apps|removals) ;;
  *) printf 'usage: just import-from-machine [all|apps|browser|codex|claude|thaw|raycast|files|web-apps|removals]\n' >&2; exit 64 ;;
esac
if [[ ! -t 0 ]]; then
  printf 'Run just import-from-machine in an interactive terminal.\n' >&2
  exit 2
fi
if [[ "$scope" == thaw ]]; then
  exec bash scripts/export-thaw.sh
fi

printf 'Existing repo changes (left in place):\n'
git status --short
if [[ "$scope" == all || "$scope" == apps ]]; then
  bun scripts/sync-review.ts preview "$scope"
  bun scripts/desktop-apps.ts import
  bun scripts/sync-review.ts import
fi
if [[ "$scope" == removals ]]; then
  bun scripts/desktop-apps.ts review
fi
if [[ "$scope" == all || "$scope" == codex ]]; then
  printf '\nReview Codex settings that changed in the app (config/codex/config.toml):\n'
  bun scripts/codex-config-sync.ts save
fi
if [[ "$scope" == all || "$scope" == claude ]]; then
  printf '\nReview declared Claude Desktop preferences (config/app-preferences.json):\n'
  bun scripts/app-preferences.ts save
fi
if [[ "$scope" == all || "$scope" == browser ]]; then
  printf '\nResolve declared browser extensions one at a time.\n'
  if bun scripts/browser-extension-review.ts resolve "$repo_dir"; then
    :
  else
    browser_status=$?
    if [[ "$scope" == all && "$browser_status" == 2 ]]; then
      printf 'Browser extensions are UNVERIFIED; continuing with Thaw.\n' >&2
      printf 'Run just import-from-machine browser from a Terminal with Chrome profile access later.\n' >&2
    else
      exit "$browser_status"
    fi
  fi
fi
if [[ "$scope" == all || "$scope" == apps || "$scope" == web-apps ]]; then
  bun scripts/safari-web-apps.ts capture
fi
if [[ "$scope" == all ]]; then
  printf 'Import an updated Thaw profile? [y/N] '
  IFS= read -r answer
  if [[ "$answer" == y || "$answer" == Y ]]; then bash scripts/export-thaw.sh; fi
fi
if [[ "$scope" == all || "$scope" == raycast ]]; then
  printf '\n[PAUSED] Raycast export/import is disabled for the Spotlight trial.\n'
  printf 'Review Raycast hotkey drift with just diff settings; no Raycast export is requested.\n'
fi
if [[ "$scope" == all || "$scope" == files ]]; then
  printf 'Docker settings import, export, and apply are disabled for now.\n'
  printf '\nReview live app JSON/JSONC that does not already resolve to the repo.\n'
  printf 'Unknown machine-only keys can contain private data. Inspect each target before committing.\n'
  report="$(bun scripts/repo-settings-import.ts "$repo_dir" --json)"
  while IFS= read -r row; do
    id="$(jq -r '.id' <<< "$row")"
    [[ "$id" == docker-settings-store ]] && continue
    status="$(jq -r '.status' <<< "$row")"
    repo_file="$(jq -r '.repo' <<< "$row")"
    live_file="$(jq -r '.live' <<< "$row")"
    printf '\n%s: %s\n  machine: %s\n  repo: %s\n' "$id" "$status" "$live_file" "$repo_file"
    if [[ "$status" == json_differs ]]; then
      printf 'This replaces the entire repo array with the live copy and strips JSONC comments.\n'
    else
      jq -r '.only_live_keys[] | "  new key: " + .' <<< "$row"
      printf 'Repo values win for keys already declared; JSON formatting may change.\n'
    fi
    printf 'Import this one file into the repo? Type yes to proceed: '
    IFS= read -r answer < /dev/tty || exit 1
    [[ "$answer" == yes ]] || continue
    case "$id" in
      antigravity-ide-settings|vscode-family-settings|vscode-family-keybindings)
        bun scripts/repo-settings-import.ts "$repo_dir" --only "$id" --write-jsonc-vscode
        ;;
      *)
        bun scripts/repo-settings-import.ts "$repo_dir" --only "$id" --write-lossy
        ;;
    esac
    git diff --stat -- "$repo_file"
  done < <(jq -c '.[] | select((.status == "report" and (.only_live_keys | length > 0)) or .status == "json_differs")' <<< "$report")
  printf 'Unreadable and text-only settings remain unimported; inspect just diff for those.\n'
fi

printf '\nRepo-backed files already record edits through their symlinks. Review their diffs:\n'
taplo lint config/codex/config.toml
jq -e . config/app-preferences.json config/raycast/settings.json config/thaw/profile.json > /dev/null
git status --short
git diff --stat -- config/codex/config.toml config/app-preferences.json config/thaw/profile.json config/raycast/settings.json
printf '\nCustom macOS defaults and unlisted app keys require a deliberate declaration change.\n'
printf 'Run just diff to identify those; no unknown app state was copied into the repo.\n'
printf 'Review git diff before committing. Nothing was applied, restarted, staged, or pushed.\n'
