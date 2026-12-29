#!/usr/bin/env bash
# Capture a native Thaw profile export for the guided import/apply step in just apply-to-machine.
set -euo pipefail

repo_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
destination="${repo_dir}/config/thaw/profile.json"
profile_name="Ro Machine Current"
suggested="${HOME}/Desktop/${profile_name}.json"
source="${1:-}"
export_marker=""

if [[ -z "$source" ]]; then
  export_marker="$(mktemp)"
  trap 'rm -f "$export_marker"' EXIT
  cat <<EOF
1. Open Thaw Settings → Profiles.
2. Next to $profile_name, click … → Update from Menu Bar.
3. Click … → Export.
4. Save as $profile_name.json on your Desktop.
EOF
  if [[ ! -t 0 ]]; then
    printf 'Import the saved file with just export-thaw "%s".\n' "$suggested"
    exit 0
  fi
  open "thaw://open-settings"
  printf '\nPress Enter after saving, or type skip: '
  IFS= read -r source
  if [[ "$source" == skip ]]; then
    printf 'Thaw export skipped; the repo profile was not changed.\n'
    exit 0
  fi
  source="${source:-$suggested}"
  if [[ "$source" == "$suggested" && ! "$source" -nt "$export_marker" ]]; then
    printf 'Save a fresh copy of %s and try again.\n' "$suggested" >&2
    exit 1
  fi
fi

# Expand a literal ~/ entered at the prompt without evaluating shell input.
if [[ "$source" == '~/'* ]]; then
  source="${HOME}/${source:2}"
fi

scratch="$(mktemp -d)"
output_tmp=""
trap 'rm -rf "$scratch"; if [[ -n "$output_tmp" ]]; then rm -f "$output_tmp"; fi; if [[ -n "$export_marker" ]]; then rm -f "$export_marker"; fi' EXIT
if ! jq -e --arg name "$profile_name" '
  select(.version == 1 and (.entries | type == "array"))
  | .entries |= map(select(.profile.name == $name))
  | select(.entries | length == 1)
' "$source" > "$scratch/input.json"; then
  printf 'Expected exactly one "%s" profile in %s.\n' "$profile_name" "$source" >&2
  exit 1
fi

# Thaw 3 native exports wrap profiles as {version: 1, entries: [{profile: ...}]}.
# Check the identifying fields without discarding additional native fields.
if ! jq -e -s '
  length == 1 and
  (.[0] | type == "object" and .version == 1 and
    (.entries | type == "array" and length == 1 and all(.[];
      .profile | type == "object" and
      (.name | type == "string") and
      (.generalSettings | type == "object") and
      (.appearanceConfiguration | type == "object") and
      (.menuBarLayout |
        type == "object" and
        (.itemOrder | type == "object" and
          (.visible | type == "array") and
          (.hidden | type == "array")) and
        (.itemSectionMap | type == "object"))
    )))
' "$scratch/input.json" > /dev/null; then
  printf 'Expected a native export containing one Thaw profile. Export that profile, then retry.\n' >&2
  exit 1
fi

mkdir -p "$(dirname -- "$destination")"
output_tmp="$(mktemp "${destination}.XXXXXX")"
jq --sort-keys . "$scratch/input.json" > "$output_tmp"
chmod 0644 "$output_tmp"
mv -f -- "$output_tmp" "$destination"
output_tmp=""
printf 'Imported %s into config/thaw/profile.json.\n' "$profile_name"
