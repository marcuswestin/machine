#!/bin/bash
# Observe only the app's sanitized BLE diagnostics. Never request clips or command the pendant.
set -euo pipefail
cd "$(dirname "$0")/.."
temp=$(mktemp -d)
trap 'rm -f "$temp/trace" "$temp/before" "$temp/devices.json"; rmdir "$temp"' EXIT
summarize() {
  awk 'FNR == 1 {
    for (i = 1; i <= NF; i++) {
      split($i, pair, "=")
      if (pair[2] !~ /^[0-9]+$/) malformed = 1
      if (NR == 1) before[pair[1]] = pair[2]
      else after[pair[1]] = pair[2]
    }
  }
  END {
    split("info passes windows records failures disconnects uptime automatic manual", keys)
    for (i = 1; i <= 9; i++) {
      k = keys[i]
      if (!(k in before) || !(k in after)) malformed = 1
      diff[k] = after[k] - before[k]
      if (diff[k] < 0) malformed = 1
      if (i <= 6) printf "%s=%d ", k, diff[k]
    }
    split("written dropped skipped ringChanges", extra)
    for (i = 1; i <= 4; i++) {
      k = extra[i]
      if (k in before && k in after) {
        diff[k] = after[k] - before[k]
        if (diff[k] < 0) malformed = 1
        printf "%s=%d ", k, diff[k]
      }
    }
    print ""
    if (malformed || diff["uptime"] <= 0 || diff["failures"] || diff["disconnects"] || diff["info"] < 2 ||
        diff["skipped"] || diff["ringChanges"]) {
      print "FAIL: connection, marker or polling interrupted"
      exit 1
    }
    if (diff["automatic"] || before["manual"] || after["manual"]) {
      print "INCONCLUSIVE: transfer mode changed or manual transfer active"
      exit 2
    }
    if (after["automatic"] && (diff["windows"] < 2 || diff["passes"] < 2 || diff["records"] < 2)) {
      print "INCONCLUSIVE: fewer than two complete import passes"
      exit 2
    }
    print after["automatic"] ? "PASS: automatic import" : "PASS: INFO polling only"
  }' "$temp/before" "$temp/trace"
}

if [[ ${1:-} == self-test ]]; then
  printf '%s\n' 'uptime=10 automatic=1 manual=0 info=3 passes=1 windows=2 records=72 failures=0 disconnects=0 written=72 dropped=0 skipped=0 ringChanges=0' > "$temp/before"
  check() {
    printf '%s\n' "$2" > "$temp/trace"
    result=0
    summarize >/dev/null || result=$?
    [[ $result == "$1" ]]
  }
  sample='uptime=120000 automatic=1 manual=0 info=20 passes=3 windows=5 records=180 failures=0 disconnects=0 written=180 dropped=2 skipped=0 ringChanges=0'
  check 0 "$sample"
  check 1 "${sample/failures=0/failures=1}"
  check 1 "${sample/disconnects=0/disconnects=1}"
  check 1 "${sample/uptime=120000/uptime=4}"
  check 1 "${sample/info=20/info=3}"
  check 1 "${sample/records=180/records=bad}"
  check 1 "${sample/skipped=0/skipped=1}"
  check 1 "${sample/ringChanges=0/ringChanges=1}"
  check 2 "${sample/passes=3/passes=2}"
  check 2 "${sample/manual=0/manual=1}"
  check 2 "${sample/windows=5/windows=2}"
  echo "PASS: 11 BLE soak fixtures"
  exit 0
fi
app=.build/Xcode/Build/Products/Debug-iphoneos/OmiBench.app
bundle=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")
if [[ -z "${DEVICE_ID:-}" ]]; then
  xcrun devicectl list devices --json-output "$temp/devices.json" >/dev/null 2>&1
  DEVICE_ID=$(jq -er '[.result.devices[] | select(.hardwareProperties.deviceType == "iPhone"
    and .hardwareProperties.ecid != null
    and .connectionProperties.pairingState == "paired" and .connectionProperties.tunnelState != "unavailable")]
    | select(length == 1) | .[0].hardwareProperties.udid' "$temp/devices.json")
fi
domain=(--device "$DEVICE_ID" --domain-type appDataContainer --domain-identifier "$bundle" --timeout 15)
read_trace() {
  xcrun devicectl device copy from "${domain[@]}" --source Documents/ble-qa.txt --destination "$1" \
    >/dev/null 2>&1 || { echo "BLE marker unavailable. Check phone access and app version." >&2; exit 1; }
}
case "${1:-trace}" in
  status)
    xcrun devicectl device info files "${domain[@]}" --subdirectory "Library/Application Support/Pendant" \
      --no-recurse --search .automatic.json 2>/dev/null |
      awk '/\.automatic\.json/{found=1}END{print "Automatic cursor present:", found ? "yes" : "no"}'
    ;;
  trace)
    read_trace "$temp/trace"
    cat "$temp/trace"
    ;;
  soak)
    seconds=${2:-180}
    [[ "$seconds" =~ ^[1-9][0-9]*$ ]] || exit 2
    read_trace "$temp/before"
    sleep "$seconds"
    read_trace "$temp/trace"
    summarize
    ;;
  *) echo "Usage: bash Fixtures/ble-qa.sh [status|trace|soak seconds|self-test]" >&2; exit 2 ;;
esac
