#!/bin/bash
# Packs an app into a disk image with the Applications folder next to it.
#   scripts/make-dmg.sh <app> <file.dmg>
set -euo pipefail
APP="$1" DMG="$2"
BACKGROUND="$(dirname "$0")/dmg-background.swift"
NAME=$(basename "$APP" .app)

WORK=$(mktemp -d)
MOUNT="$WORK/mount"
trap 'hdiutil detach "$MOUNT" -quiet -force 2>/dev/null || true; rm -rf "$WORK"' EXIT
mkdir -p "$WORK/content/.background" "$MOUNT"
swift "$BACKGROUND" "$WORK/1x.png" 1
swift "$BACKGROUND" "$WORK/2x.png" 2
tiffutil -cathidpicheck "$WORK/1x.png" "$WORK/2x.png" -out "$WORK/content/.background/background.tiff" 2>/dev/null
ditto "$APP" "$WORK/content/$NAME.app"
ln -s /Applications "$WORK/content/Applications"
hdiutil create -quiet -volname "$NAME" -srcfolder "$WORK/content" -fs HFS+ -format UDRW "$WORK/draft.dmg"

# Finder keeps the window size and icon places inside the image.
hdiutil attach "$WORK/draft.dmg" -quiet -noautoopen -mountpoint "$MOUNT"
osascript - "$MOUNT" "$NAME.app" >/dev/null <<'SCRIPT'
on run {mountPath, appName}
  tell application "Finder"
    set image to (POSIX file mountPath) as alias
    open image
    set view to container window of image
    set current view of view to icon view
    set toolbar visible of view to false
    set statusbar visible of view to false
    set pathbar visible of view to false
    set sidebar width of view to 0
    set options to icon view options of view
    set arrangement of options to not arranged
    set background picture of options to file ".background:background.tiff" of image
    set icon size of options to 128
    set text size of options to 13
    set position of item appName of image to {170, 180}
    set position of item "Applications" of image to {470, 180}
    -- Some people let Finder show hidden files. Left alone, these would cover the picture and push the
    -- icons down, so they go outside the window.
    repeat with folderName in {".background", ".fseventsd"}
      try
        set position of item folderName of image to {900, 180}
      end try
    end repeat
    update image without registering applications
    -- Last, because hiding the bars resizes the window, and saved only if the window stays open a moment.
    set bounds of view to {200, 200, 840, 600}
    delay 2
    close view
    delay 1
  end tell
end run
SCRIPT
sync
hdiutil detach "$MOUNT" -quiet
rm -f "$DMG"
hdiutil convert "$WORK/draft.dmg" -quiet -format UDZO -o "$DMG"
