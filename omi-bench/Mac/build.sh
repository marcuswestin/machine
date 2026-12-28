#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p ../.build/Mac
configuration=${CONFIGURATION:-Debug}
run=false
if [[ ${1:-} == run ]]; then
  run=true
  shift
fi
info="../.build/Xcode/Build/Products/Debug-iphoneos/OmiBench.app/Info.plist"
if [[ -z "${OMI_IOS_BUNDLE_IDENTIFIER:-}" && -f "$info" ]]; then
  OMI_IOS_BUNDLE_IDENTIFIER=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$info")
fi
OMI_IOS_BUNDLE_IDENTIFIER=${OMI_IOS_BUNDLE_IDENTIFIER:-local.omibench.dev}
xcodebuild -project OmiBenchMac.xcodeproj -scheme OmiBenchMac \
  -configuration "$configuration" -derivedDataPath ../.build/Mac \
  -clonedSourcePackagesDirPath "$PWD/../.build/Xcode/SourcePackages" \
  -destination 'platform=macOS,arch=arm64' -quiet ALWAYS_SEARCH_USER_PATHS=NO \
  OMI_IOS_BUNDLE_IDENTIFIER="$OMI_IOS_BUNDLE_IDENTIFIER" "$@" build
if $run; then
  open -g ../.build/Mac/Build/Products/"$configuration"/OmiBenchMac.app
fi
