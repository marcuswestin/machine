#!/bin/bash
set -euo pipefail
exec </dev/null
cd "$(dirname "$0")/.."
root=$PWD
if [[ ${1:-} != --built ]]; then ./install.sh simulator; fi
out="$root/.build/group-qa"
mkdir -p "$out"
phone=$(xcrun simctl create "Omi Bench group QA" com.apple.CoreSimulator.SimDeviceType.iPhone-17)
trap 'xcrun simctl shutdown "$phone" >/dev/null 2>&1 || true; xcrun simctl delete "$phone"' EXIT
xcrun simctl bootstatus "$phone" -b >/dev/null
xcrun simctl ui "$phone" appearance dark
bundle=local.omibench.dev
xcrun simctl install "$phone" "$root/.build/Xcode/Build/Products/Debug-iphonesimulator/OmiBench.app"
container=$(xcrun simctl get_app_container "$phone" "$bundle" data)
docs="$container/Documents"
speech() {
  say -v "$1" -r 145 -o "$docs/$2.wav" --file-format=WAVE --data-format=LEI16@16000 "$3"
}
speech Samantha thought "I should bring a camera for our walk."
speech Samantha question "Shall we meet at the bridge after lunch?"
speech Daniel answer "Yes, I can meet you at the bridge at two."
speech Samantha reply "Great, I will bring the map as well."
speech Samantha unknown "Sounds good."
speech Daniel mixed "Is the park open? Yes, until nine. Maybe. Great!"
speech Samantha today "Remember to charge the camera before leaving."
speech Samantha pending "I need to pick up the batteries."
speech Samantha failed "The batteries are in the drawer."
speech Samantha comment "Bring an extra battery."

python3 - "$docs/quiet.wav" <<'PY'
import sys, wave
with wave.open(sys.argv[1], "wb") as out:
    out.setparams((1, 2, 16000, 0, "NONE", ""))
    out.writeframes(bytes(16000))
PY

for screen in history search recordings recordings-scroll conversation monologue current recording comment match status release save-location resume-location save-nested resume-nested quiet bookmarks; do
  for attempt in 1 2 3; do
    if xcrun simctl launch "$phone" "$bundle" --group-qa "--group-screen=$screen"; then break; fi
    if [[ $attempt == 3 ]]; then exit 1; fi
    sleep 3
  done
  report="$docs/group-$screen.json"
  for attempt in {1..30}; do
    if [[ -s "$report" ]]; then break; fi
    sleep 1
  done
  if [[ $screen == history ]]; then
    jq -e '(.groups | length) == 2 and (.current | length) == 3 and (.revisions | length) == 2 and (.comments | length) == 1' "$report"
  elif [[ $screen == quiet ]]; then
    jq -e '(.current | length) == 5' "$report"
  else
    cmp "$docs/group-history.json" "$report"
  fi
  sleep 1
  xcrun simctl io "$phone" screenshot "$out/$screen.png"
  xcrun simctl terminate "$phone" "$bundle"
done
echo "Verified group playback, comment links, navigation restoration and sequential playback across eighteen dark-mode launches."
