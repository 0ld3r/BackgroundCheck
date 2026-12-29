#!/bin/bash
# Builds, signs, notarizes and packages a release. Publishes nothing: the last lines it prints
# are the commands that do.
#
#   scripts/release.sh             full release
#   scripts/release.sh --dry-run   same steps without the Developer ID and Apple's notary service
#
# Before the first release, save the notary credentials in the keychain:
#   xcrun notarytool store-credentials backgroundcheck --apple-id <Apple ID> --team-id <team>
# It asks for an app-specific password from account.apple.com.
set -euo pipefail
cd "$(dirname "$0")/.."

PROFILE="${NOTARY_PROFILE:-backgroundcheck}"
TAP="${TAP_DIR:-../homebrew-tap}"
DRY_RUN=""
[ "${1:-}" = "--dry-run" ] && DRY_RUN=1

fail() { echo "error: $*" >&2; exit 1; }

VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)
APP="build/BackgroundCheck.app"
DMG="dist/BackgroundCheck-$VERSION.dmg"

if [ -z "$DRY_RUN" ]; then
  [ -z "$(git status --porcelain)" ] || fail "commit your changes first"
  ! git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null || fail "v$VERSION is already tagged, raise the version in Info.plist"
  if [ -z "${SIGN_ID:-}" ]; then
    SIGN_ID=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)
  fi
  [ -n "$SIGN_ID" ] || fail "no Developer ID Application certificate in the keychain"
  export SIGN_ID
fi

swift test
./scripts/build-app.sh

# The binary must not carry paths from the machine that built it.
# grep has to read to the end: with -q it closes the pipe early and the match is lost.
if strings -a "$APP/Contents/MacOS/BackgroundCheck" | grep -c "$HOME" >/dev/null; then
  fail "the binary contains paths from this Mac"
fi

notarize() {
  # A rejected submission can still exit with 0, so the status is read from the result.
  xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait --output-format json > dist/notary.json
  STATUS=$(plutil -extract status raw dist/notary.json)
  if [ "$STATUS" != "Accepted" ]; then
    xcrun notarytool log "$(plutil -extract id raw dist/notary.json)" --keychain-profile "$PROFILE" || true
    fail "notarization of $1 ended with status $STATUS"
  fi
}

rm -rf dist
mkdir -p dist

if [ -z "$DRY_RUN" ]; then
  # The app gets a ticket of its own, so it opens without a network connection after it has been
  # copied out of the disk image.
  ditto -c -k --keepParent "$APP" dist/app.zip
  notarize dist/app.zip
  rm dist/app.zip
  xcrun stapler staple "$APP"
  spctl --assess --type execute --verbose=2 "$APP"
fi

./scripts/make-dmg.sh "$APP" "$DMG"

if [ -z "$DRY_RUN" ]; then
  codesign --timestamp --sign "$SIGN_ID" "$DMG"
  notarize "$DMG"
  xcrun stapler staple "$DMG"
  spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
fi

SHA=$(shasum -a 256 "$DMG" | cut -d' ' -f1)
echo "$SHA  $(basename "$DMG")" > "$DMG.sha256"
echo
echo "$DMG"
echo "sha256 $SHA"

if [ -n "$DRY_RUN" ]; then
  echo "Dry run: not signed for distribution, not notarized, cask not touched."
  exit 0
fi

CASK="$TAP/Casks/backgroundcheck.rb"
if [ -f "$CASK" ]; then
  sed -i '' -e "s/^  version \".*\"/  version \"$VERSION\"/" -e "s/^  sha256 \".*\"/  sha256 \"$SHA\"/" "$CASK"
  echo "Updated $CASK"
fi

cat <<NEXT

To publish:
  git tag v$VERSION && git push origin main v$VERSION
  gh release create v$VERSION "$DMG" "$DMG.sha256" --title "BackgroundCheck $VERSION" --generate-notes
  git -C "$TAP" commit -am "backgroundcheck $VERSION" && git -C "$TAP" push
NEXT
