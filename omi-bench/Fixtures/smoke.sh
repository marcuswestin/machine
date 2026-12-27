#!/bin/bash
set -euo pipefail
exec </dev/null
cd "$(dirname "$0")/.."
root=$PWD
./install.sh simulator
work=$(mktemp -d)
cd "$work"
if [[ ${2:-} == --dialogue ]]; then
  say -v Samantha -o english.aiff --data-format=BEI16@22050 "The green bicycle is near the station. Shall we meet there at nine? I have a map of the river trail and a picnic lunch for everyone. We should reach the bridge by noon."
  say -v Daniel -o swedish.aiff --data-format=BEI16@22050 "That sounds like a good plan. I can bring the water bottles and a camera. After lunch we could take the path through the old forest and head back before sunset."
else
  say -v Samantha -o english.aiff --data-format=BEI16@22050 "The green bicycle is near the station. Shall we meet there at nine?"
  say -v Alva -o swedish.aiff --data-format=BEI16@22050 "Ja, det passar bra. Vi ses vid den gröna cykeln klockan nio."
fi
swift "$root/Fixtures/make.swift"
phone=$(xcrun simctl create "Omi Bench disposable" com.apple.CoreSimulator.SimDeviceType.iPhone-17)
trap 'xcrun simctl shutdown "$phone" >/dev/null 2>&1 || true; xcrun simctl delete "$phone"; rm -rf "$work"' EXIT
xcrun simctl bootstatus "$phone" -b >/dev/null
bundle=local.omibench.dev
xcrun simctl install "$phone" "$root/.build/Xcode/Build/Products/Debug-iphonesimulator/OmiBench.app"
container=$(xcrun simctl get_app_container "$phone" "$bundle" data)
cp ./*.wav "$container/Documents/"
# SpringBoard on a newly created simulator can still be starting after bootstatus.
for attempt in 1 2 3; do
  if xcrun simctl launch "$phone" "$bundle" --disposable-fixtures "$@"; then break; fi
  if [[ $attempt == 3 ]]; then exit 1; fi
  sleep 5
done
for i in {1..60}; do
  if [[ -s "$container/Library/Application Support/Recordings/11111111-1111-4111-8111-111111111112/metadata.json" ]]; then break; fi
  sleep 1
done
for id in 0 1 2; do
  clip="$container/Library/Application Support/Recordings/11111111-1111-4111-8111-11111111111$id"
  jq -e 'select(.duration > 1) | [.source, .duration]' "$clip/metadata.json"
  afinfo "$clip/audio.wav" | grep '1 ch,  16000 Hz'
done
# Audio files can be ready before the launch animation has finished.
sleep 3
xcrun simctl io "$phone" screenshot "$root/.build/smoke.png"
if [[ ${1:-} == --test-local-model ]]; then
  log="$container/Documents/model-status.txt"
  for i in {1..240}; do
    state=$(cat "$log" 2>/dev/null || true)
    echo "$state"
    case "$state" in
      Complete) find "$container/Library/Application Support/Recordings" -name transcript.md -exec cat {} \; ; exit 0 ;;
      Failed*) exit 1 ;;
    esac
    sleep 5
  done
  exit 1
fi
