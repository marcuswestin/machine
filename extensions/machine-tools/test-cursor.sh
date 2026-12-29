#!/usr/bin/env bash
set -euo pipefail

extension_dir="$(cd "$(dirname "$0")" && pwd)"
root="$(mktemp -d "${TMPDIR:-/tmp}/machine-hunk-probe.XXXXXX")"
repo="$root/fixture"
mkdir -p "$repo"
git -C "$repo" init -q --template=
seq 1 60 > "$repo/sample.txt"
git -C "$repo" add -- sample.txt
git -C "$repo" -c core.hooksPath=/dev/null -c commit.gpgsign=false \
  -c user.name="Machine Tools Fixture" -c user.email="fixture@example.invalid" \
  commit -qm "Fixture baseline"
awk 'NR == 30 { $0 = "30 staged" } { print }' "$repo/sample.txt" > "$repo/temp"
mv "$repo/temp" "$repo/sample.txt"
git -C "$repo" add -- sample.txt
awk 'NR == 5 { $0 = "5 unstaged" } NR == 55 { $0 = "55 keep" } { print }' \
  "$repo/sample.txt" > "$repo/temp"
mv "$repo/temp" "$repo/sample.txt"
printf 'Probe fixture: %s\n' "$repo"
if [[ "${1:-}" == "--prepare-only" ]]; then exit 0; fi

exec "/Applications/Cursor.app/Contents/Resources/app/bin/cursor" \
  --new-window \
  --enable-proposed-api machine-local.machine-tools \
  --extensionDevelopmentPath "$extension_dir" "$repo"
