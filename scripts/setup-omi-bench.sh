#!/usr/bin/env bash
set -euo pipefail

repo_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
applications="${MACHINE_APPLICATIONS_DIR:-/Applications}"
target="$applications/OmiBenchMac.app"
configuration="${CONFIGURATION:-Debug}"
product="$repo_dir/omi-bench/.build/Mac/Build/Products/$configuration/OmiBenchMac.app"

# Use the companion's existing build to pick up the paired iPhone's bundle ID.
CONFIGURATION="$configuration" bash "$repo_dir/omi-bench/Mac/build.sh"
stage="$(mktemp -d "$applications/.omi-bench.XXXXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
app="$stage/OmiBenchMac.app"
ditto "$product" "$app"
codesign --force --sign - "$app"
codesign --verify --strict "$app"

bundle_id() {
  plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist"
}

expected="$(jq -er '.manual[] | select(.name == "OmiBenchMac") | .id' "$repo_dir/config/desktop-apps.json")"
[[ "$(bundle_id "$app")" == "$expected" ]] || { echo "Unexpected Omi Bench build identity." >&2; exit 1; }

# Keep the old bundle until the verified replacement has been moved into place.
if [[ -e "$target" ]]; then
  [[ "$(bundle_id "$target")" == "$expected" ]] || { echo "Different app at $target." >&2; exit 1; }
  if ps -axo comm= | grep -Fx "$target/Contents/MacOS/OmiBenchMac" >/dev/null; then
    echo "Quit Omi Bench before replacing its running build." >&2
    exit 1
  fi
  mv "$target" "$stage/previous.app"
  trap 'if [[ -e "$stage/previous.app" && ! -e "$target" ]]; then mv "$stage/previous.app" "$target" || exit 1; fi; rm -rf -- "$stage"' EXIT
fi
mv "$app" "$target"
printf 'Installed Omi Bench at %s\n' "$target"
