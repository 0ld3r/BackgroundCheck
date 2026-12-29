#!/bin/bash
# Builds build/Wardflare.app from the Swift package.
#   scripts/build-app.sh            ad-hoc signed, for running on this Mac
#   SIGN_ID="Developer ID Application: Name (TEAMID)" scripts/build-app.sh   signed for distribution
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Wardflare"
APP="build/Wardflare.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN" "$APP/Contents/MacOS/Wardflare"
# Debug entries name the source files with their full paths on the Mac that built them.
strip -Sx "$APP/Contents/MacOS/Wardflare"
# Sparkle installs updates. Its XPC services are for sandboxed apps, and the headers for building.
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
ditto .build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework "$SPARKLE"
for part in XPCServices Headers PrivateHeaders Modules; do rm -rf "$SPARKLE/$part" "$SPARKLE/Versions/B/$part"; done
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp -R Resources/*.lproj "$APP/Contents/Resources/"
cp LICENSE "$APP/Contents/Resources/LICENSE.txt"
cp .build/checkouts/Sparkle/LICENSE "$APP/Contents/Resources/Sparkle-LICENSE.txt"

# The icon is drawn by the app itself, so there is no binary artwork in the repository.
ICONSET="build/AppIcon.iconset"
rm -rf "$ICONSET" && mkdir -p "$ICONSET"
"$APP/Contents/MacOS/Wardflare" --icon build/icon-1024.png
for size in 16 32 128 256 512; do
  sips -z $size $size build/icon-1024.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) build/icon-1024.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

# The hardened runtime blocks Apple events, which moving an item to the Trash through Finder needs.
# Local builds use the same options, so they behave like the released app.
ENTITLEMENTS="build/Wardflare.entitlements"
cp Resources/Wardflare.entitlements "$ENTITLEMENTS"
if [ -n "${SIGN_ID:-}" ]; then
  SIGN=(--force --options runtime --timestamp --sign "$SIGN_ID")
else
  SIGN=(--force --options runtime --sign -)
  # The hardened runtime loads a framework only from the same developer, and a local signature has none.
  /usr/libexec/PlistBuddy -c "Add :com.apple.security.cs.disable-library-validation bool true" "$ENTITLEMENTS"
fi
# From the inside out: a signature covers the signatures inside it.
for part in "$SPARKLE/Versions/B/Autoupdate" "$SPARKLE/Versions/B/Updater.app" "$SPARKLE"; do codesign "${SIGN[@]}" "$part"; done
codesign "${SIGN[@]}" --entitlements "$ENTITLEMENTS" "$APP"
codesign --verify --strict --deep "$APP"
echo "Built $APP ($(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist"))"
