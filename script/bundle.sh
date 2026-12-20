#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:-debug}
flags=(-c "$mode" --jobs 3)
if [[ "${UNIVERSAL:-0}" == 1 ]]; then flags+=(--arch arm64 --arch x86_64); fi
swift build "${flags[@]}" --product TintChord
binary="$(swift build "${flags[@]}" --show-bin-path)/TintChord"
app=dist/TintChord.app
mkdir -p dist
stage=$(mktemp -d dist/staging.XXXXXX)
trap 'rm -rf "$stage"' EXIT
resources="$stage/TintChord.app/Contents/Resources"
mkdir -p "$stage/TintChord.app/Contents/MacOS" "$resources" "$stage/TintChord.iconset"
cp Resources/Info.plist "$stage/TintChord.app/Contents/"
plutil -lint "$stage/TintChord.app/Contents/Info.plist"
cp "$binary" "$stage/TintChord.app/Contents/MacOS/"
for size in 16 32 128 256 512; do
    file="$stage/TintChord.iconset/icon_${size}x${size}"
    sips -z "$size" "$size" Resources/TintChord.png --out "$file.png" >/dev/null
    sips -z "$((size * 2))" "$((size * 2))" Resources/TintChord.png --out "$file@2x.png" >/dev/null
done
iconutil -c icns "$stage/TintChord.iconset" -o "$resources/TintChord.icns"
codesign --force --sign - "$stage/TintChord.app"
codesign --verify --strict --deep "$stage/TintChord.app"
if [[ -e "$app" ]]; then mv "$app" "$stage/previous.app"; fi
mv "$stage/TintChord.app" "$app"
file "$app/Contents/MacOS/TintChord"
