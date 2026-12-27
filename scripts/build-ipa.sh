#!/usr/bin/env bash
# build-ipa.sh - build a Release IPA for sideloading (AltStore, SideStore). No Apple account needed.
#
#   scripts/build-ipa.sh [version] [build]   # defaults: the values in the Xcode project
#
# The IPA is ad-hoc signed: AltStore re-signs it on install, but reads the entitlements (App
# Group) from the existing signature, so a fully unsigned app would lose the Share extension's
# link to the app. Output: build/UncTube.ipa
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
out="$root/build"
derived="${SMARTTUBE_DERIVED_DATA:-$HOME/DevTemp/smarttube/derived-data/xcode}"

settings=(CODE_SIGNING_ALLOWED=NO)
[[ -n "${1:-}" ]] && settings+=("MARKETING_VERSION=$1")
[[ -n "${2:-}" ]] && settings+=("CURRENT_PROJECT_VERSION=$2")

xcodebuild build -workspace "$root/SmartTube.xcworkspace" -scheme SmartTube -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath "$derived" -quiet "${settings[@]}"

rm -rf "$out/Payload" "$out/UncTube.ipa"
mkdir -p "$out/Payload"
app="$out/Payload/SmartTube.app"
ditto "$derived/Build/Products/Release-iphoneos/SmartTube.app" "$app"

# Inside out: the extension first, then the app that contains it.
codesign --force --sign - --entitlements "$root/SmartTubeApp/ShareExtension/SmartTubeShareExtension.entitlements" \
    "$app/PlugIns/SmartTubeShareExtension.appex"
codesign --force --sign - --entitlements "$root/SmartTubeApp/SmartTubeApp/SmartTubeApp.entitlements" "$app"
codesign --verify --deep --strict "$app"

(cd "$out" && zip -qry UncTube.ipa Payload)
rm -rf "$out/Payload"
echo "built $out/UncTube.ipa"
