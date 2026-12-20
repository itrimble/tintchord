#!/bin/bash
# Run on a signed-in Mac with Developer ID, notarytool and dmgbuild 2.0.0.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${SIGN_IDENTITY:?Choose a Developer ID Application signing identity}"
: "${NOTARY_PROFILE:?Set the keychain profile name for notarytool}"
command -v dmgbuild >/dev/null
source script/detach.sh
bash script/test-detach.sh
[[ -z "$(git status --porcelain)" ]] || { echo "Build from a clean checkout." >&2; exit 1; }
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
swift test --jobs 3
UNIVERSAL=1 ./script/bundle.sh release
work="$(mktemp -d)"
mounted=0
cleanup() {
  if [[ "$mounted" == 1 ]]; then detach_verification_volume "$work/volume" || return 1; fi
  if [[ "$mounted" == busy ]]; then return 1; fi
  rm -rf "$work"
}
trap cleanup EXIT
app="$work/TintChord.app"
dmg="$work/TintChord-$version.dmg"
ditto --norsrc dist/TintChord.app "$app"
lipo "$app/Contents/MacOS/TintChord" -verify_arch arm64
lipo "$app/Contents/MacOS/TintChord" -verify_arch x86_64
codesign --force --timestamp --options runtime --sign "$SIGN_IDENTITY" "$app"
codesign --verify --deep --strict --verbose=2 "$app"
codesign -dvv "$app" 2>&1 | grep 'Authority=Developer ID Application'
submit() {
  local file="$1" result="$2"
  xcrun notarytool submit "$file" --keychain-profile "$NOTARY_PROFILE" --wait --timeout 30m --output-format json > "$result"
  cat "$result"
  [[ "$(plutil -extract status raw "$result")" == Accepted ]]
}
ditto -c -k --keepParent "$app" "$work/TintChord.zip"
submit "$work/TintChord.zip" "$work/app-notary.json"
xcrun stapler staple "$app"
xcrun stapler validate "$app"
spctl --assess --type execute --verbose=2 "$app"
/usr/bin/swift script/installer.swift "$work"
dmgbuild -s script/installer.py -D "app=$app" -D "background=$work/Install.png" "TintChord" "$dmg"
mkdir "$work/volume"
hdiutil attach "$dmg" -nobrowse -readonly -mountpoint "$work/volume"
mounted=1
codesign --verify --deep --strict "$work/volume/TintChord.app"
xcrun stapler validate "$work/volume/TintChord.app"
[[ "$(readlink "$work/volume/Applications")" == "/Applications" ]]
if ! detach_verification_volume "$work/volume"; then
  mounted=busy
  exit 1
fi
mounted=0
codesign --force --timestamp --sign "$SIGN_IDENTITY" "$dmg"
submit "$dmg" "$work/dmg-notary.json"
xcrun stapler staple "$dmg"
xcrun stapler validate "$dmg"
codesign --verify --verbose=2 "$dmg"
spctl --assess --type open --context context:primary-signature --verbose=2 "$dmg"
hdiutil verify "$dmg"
mkdir -p dist/release
cp "$dmg" dist/release/
cp "$work"/{app,dmg}-notary.json dist/release/
(cd dist/release && shasum -a 256 "TintChord-$version.dmg" > "TintChord-$version.dmg.sha256")
echo "Accepted and verified at $(git rev-parse HEAD)"
