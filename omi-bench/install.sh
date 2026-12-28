#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
derived="$PWD/.build/Xcode"
project=(-project OmiBench.xcodeproj -scheme OmiBench -configuration Debug -derivedDataPath "$derived")
build() {
  xcodebuild "${project[@]}" -onlyUsePackageVersionsFromResolvedFile -quiet "$@" build
}
case "${1:-install}" in
  test) exec swift test ;;
  simulator) build -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO; exit ;;
  unsigned) build -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO; exit ;;
  install|trial|voice-trial|qa-import|rebuild|model-qa|community-qa) ;;
  *) echo "Usage: $0 [install|trial|voice-trial|qa-import|rebuild|model-qa|community-qa|test|simulator|unsigned]" >&2; exit 2 ;;
esac

if [[ -z "${TEAM_ID:-}" ]]; then
  # An Apple Development certificate's organizational unit is the signing team.
  identities=$(security find-identity -v -p codesigning | grep -c '"Apple Development:' || true)
  if [[ "$identities" != 1 ]]; then
    echo "Select your Apple Development team in Xcode, then set TEAM_ID explicitly." >&2
    exit 1
  fi
  TEAM_ID=$(security find-certificate -c 'Apple Development:' -p |
    openssl x509 -noout -subject -nameopt multiline | awk '/organizationalUnitName/ {print $NF}')
fi
[[ "$TEAM_ID" =~ ^[A-Z0-9]{10}$ ]] || { echo "Invalid TEAM_ID" >&2; exit 1; }
bundle="local.omibench.$TEAM_ID"
inventory=$(mktemp -d)
trap 'rm -f "$inventory/devices.json"; rmdir "$inventory"' EXIT
xcrun devicectl list devices --json-output "$inventory/devices.json" >/dev/null
# CoreDevice may omit reality and developerModeStatus until a tunnel is opened.
phone=$(jq -r --arg requested "${DEVICE_ID:-}" '
  [.result.devices[] | select(.hardwareProperties.deviceType == "iPhone"
    and .hardwareProperties.ecid != null and .connectionProperties.pairingState == "paired"
    and .connectionProperties.tunnelState != "unavailable")
    | .hardwareProperties.udid | select($requested == "" or . == $requested)]
  | if length == 1 then .[0] else empty end' "$inventory/devices.json")
if [[ -z "$phone" ]]; then
  echo "Connect and trust one iPhone, or set DEVICE_ID to its UDID from xcrun devicectl list devices." >&2
  exit 1
fi
echo "Building Omi Bench for the paired iPhone…"
# Xcode expands plist values but leaves the iCloud container dictionary key literal.
sed "s|iCloud.\$(PRODUCT_BUNDLE_IDENTIFIER)|iCloud.$bundle|" Info.plist > .build/DeviceInfo.plist
build -destination "platform=iOS,id=$phone" -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
  DEVELOPMENT_TEAM="$TEAM_ID" PRODUCT_BUNDLE_IDENTIFIER="$bundle" OMI_INFO_PLIST=.build/DeviceInfo.plist
app="$derived/Build/Products/Debug-iphoneos/OmiBench.app"
codesign --verify --deep --strict "$app"
xcrun devicectl device info details --device "$phone" --timeout 30 >/dev/null || {
  echo "Unlock the phone, check trust and enable Settings → Privacy & Security → Developer Mode." >&2
  exit 1
}
xcrun devicectl device install app --device "$phone" "$app"
if [[ ${1:-install} == community-qa ]]; then
  xcrun devicectl device process launch --device "$phone" "$bundle" --community-qa
elif [[ ${1:-install} == model-qa ]]; then
  fixtures=$(mktemp -d)
  trap 'rm -rf "$fixtures"; rm -f "$inventory/devices.json"; rmdir "$inventory"' EXIT
  bash Fixtures/model-qa.sh "$fixtures"
  domain=(--device "$phone" --domain-type appDataContainer --domain-identifier "$bundle")
  folder="model-qa-$(uuidgen)"
  xcrun devicectl device copy to "${domain[@]}" --source "$fixtures/model-qa" --destination "Documents/$folder"
  xcrun devicectl device process launch --device "$phone" "$bundle" --model-qa "$folder"
elif [[ ${1:-install} == rebuild ]]; then
  echo "Rebuilding speaker evidence and groups from saved recordings."
  xcrun devicectl device process launch --device "$phone" "$bundle" --rebuild-groups
elif [[ ${1:-install} == qa-import ]]; then
  echo "Enabling new pendant imports and local transcription. Use only with consent."
  xcrun devicectl device process launch --device "$phone" "$bundle" --qa-import
elif [[ ${1:-install} == voice-trial ]]; then
  fixtures="$PWD/.build/VoiceTrial"
  mkdir -p "$fixtures"
  domain=(--device "$phone" --domain-type appDataContainer --domain-identifier "$bundle")
  for name in enroll repeat other; do
    voice=Samantha
    phrase="This morning we walked down to the station to meet the new arrivals. It was still early when the train came into view. We had packed a picnic with fresh fruit, sandwiches and lemonade, and we planned to spend the whole afternoon exploring the old town."
    if [[ $name == enroll ]]; then
      phrase="There was a long path through the garden that led to a small wooden bridge across the river. Every Sunday we took our bicycles out there, and sometimes stopped to watch the boats sailing past the trees on their way back to the village."
    fi
    if [[ $name == other ]]; then voice=Daniel; fi
    say -v "$voice" -r 145 -o "$fixtures/$name.wav" --file-format=WAVE --data-format=LEI16@16000 "$phrase"
    xcrun devicectl device copy to "${domain[@]}" --source "$fixtures/$name.wav" --destination "Documents/voice-trial-$name.wav"
  done
  xcrun devicectl device process launch --device "$phone" "$bundle" --voice-trial
elif [[ ${1:-install} == trial ]]; then
  fixtures="$PWD/.build/Disposable"
  mkdir -p "$fixtures"
  root=$PWD
  if [[ ! -s "$fixtures/overlap.wav" ]]; then
    (
      cd "$fixtures"
      exec </dev/null
      say -v Samantha -o english.aiff --data-format=BEI16@22050 "The green bicycle is near the station. Shall we meet there at nine?"
      say -v Alva -o swedish.aiff --data-format=BEI16@22050 "Ja, det passar bra. Vi ses vid den gröna cykeln klockan nio."
      swift "$root/Fixtures/make.swift"
    )
  fi
  domain=(--device "$phone" --domain-type appDataContainer --domain-identifier "$bundle")
  for name in solo mixed overlap; do
    xcrun devicectl device copy to "${domain[@]}" --source "$fixtures/$name.wav" --destination "Documents/$name.wav"
  done
  xcrun devicectl device process launch --device "$phone" "$bundle" --disposable-fixtures --test-local-model --compare-apple
else
  if [[ -n "${OMI_PLAY_CLIP:-}" ]]; then
    xcrun devicectl device process launch --device "$phone" "$bundle" --verify-playback "$OMI_PLAY_CLIP"
  elif [[ -n "${OMI_TEST_CLIP:-}" ]]; then
    xcrun devicectl device process launch --device "$phone" "$bundle" --verify-clip "$OMI_TEST_CLIP"
  else
    xcrun devicectl device process launch --device "$phone" "$bundle"
  fi
fi
