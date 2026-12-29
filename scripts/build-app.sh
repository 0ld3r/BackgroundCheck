#!/bin/bash
# Builds build/BackgroundCheck.app from the Swift package.
#   scripts/build-app.sh            ad-hoc signed, for running on this Mac
#   SIGN_ID="Developer ID Application: Name (TEAMID)" scripts/build-app.sh   signed for distribution
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/BackgroundCheck"
APP="build/BackgroundCheck.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/BackgroundCheck"
# Debug entries name the source files with their full paths on the Mac that built them.
strip -Sx "$APP/Contents/MacOS/BackgroundCheck"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp -R Resources/*.lproj "$APP/Contents/Resources/"
cp LICENSE "$APP/Contents/Resources/LICENSE.txt"

# The icon is drawn by the app itself, so there is no binary artwork in the repository.
ICONSET="build/AppIcon.iconset"
rm -rf "$ICONSET" && mkdir -p "$ICONSET"
"$APP/Contents/MacOS/BackgroundCheck" --icon build/icon-1024.png
for size in 16 32 128 256 512; do
  sips -z $size $size build/icon-1024.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) build/icon-1024.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

# The hardened runtime blocks Apple events, which moving an item to the Trash through Finder needs.
# Local builds use the same options, so they behave like the released app.
ENTITLEMENTS="Resources/BackgroundCheck.entitlements"
if [ -n "${SIGN_ID:-}" ]; then
  codesign --force --options runtime --timestamp --entitlements "$ENTITLEMENTS" --sign "$SIGN_ID" "$APP"
else
  codesign --force --options runtime --entitlements "$ENTITLEMENTS" --sign - "$APP"
fi
codesign --verify --strict "$APP"
echo "Built $APP ($(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist"))"
