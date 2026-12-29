#!/bin/bash
# Builds, signs, notarizes and packages a release. Publishes nothing: the last lines it prints
# are the commands that do.
#
#   scripts/release.sh             full release
#   scripts/release.sh --dry-run   same steps without the Developer ID and Apple's notary service
#
# Before the first release, save the notary credentials in the keychain:
#   xcrun notarytool store-credentials wardflare --apple-id <Apple ID> --team-id <team>
# It asks for an app-specific password from account.apple.com.
# Create the key that signs updates, too. It goes to the keychain and the public half to SUPublicEDKey in Info.plist:
#   .build/artifacts/sparkle/Sparkle/bin/generate_keys --account 0ld3r
set -euo pipefail
cd "$(dirname "$0")/.."

PROFILE="${NOTARY_PROFILE:-wardflare}"
TAP="${TAP_DIR:-../homebrew-tap}"
DRY_RUN=""
[ "${1:-}" = "--dry-run" ] && DRY_RUN=1

fail() { echo "error: $*" >&2; exit 1; }

VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)
APP="build/Wardflare.app"
DMG="dist/Wardflare-$VERSION.dmg"

# The version's section in the changelog, without its heading.
notes() { awk -v heading="## $VERSION " '/^## / { inside = index($0 " ", heading) == 1; next } inside' CHANGELOG.md; }

if [ -z "$DRY_RUN" ]; then
  [ -z "$(git status --porcelain)" ] || fail "commit your changes first"
  ! git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null || fail "v$VERSION is already tagged, raise the version in Info.plist"
  [ -n "$(notes)" ] || fail "CHANGELOG.md has no section for $VERSION"
  /usr/libexec/PlistBuddy -c 'Print SUPublicEDKey' Resources/Info.plist >/dev/null 2>&1 || fail "Info.plist has no SUPublicEDKey, so nobody could install updates"
  # Installed copies compare this number, not the version people see.
  LAST=$(git describe --tags --abbrev=0 --match 'v*')
  build_number() { plutil -extract CFBundleVersion raw -; }
  [ "$(build_number < Resources/Info.plist)" -gt "$(git show "$LAST:Resources/Info.plist" | build_number)" ] || fail "raise CFBundleVersion, $LAST has the same or a higher one"
  # Changes are tested on Intel only. The run started by hand covers Apple silicon and every macOS version.
  [ -n "$(gh run list --workflow test.yml --event workflow_dispatch --commit "$(git rev-parse HEAD)" --status success --json databaseId --jq '.[].databaseId')" ] \
    || fail "test this commit on Apple silicon first: gh workflow run test.yml"
  if [ -z "${SIGN_ID:-}" ]; then
    SIGN_ID=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)
  fi
  [ -n "$SIGN_ID" ] || fail "no Developer ID Application certificate in the keychain"
  export SIGN_ID
fi

swift test
./scripts/build-app.sh

# The binary must not carry paths from the machine that built it.
# Read as it is: strings skips the symbol table, which is where they end up.
if grep -rqa "$HOME" "$APP"; then
  fail "the app contains paths from this Mac"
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
notes > dist/notes.md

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

if [ -z "$DRY_RUN" ]; then
  # The list of versions that installed copies read. It is signed for the final disk image, so this comes last.
  mkdir dist/update
  cp "$DMG" dist/update/
  cp dist/notes.md "dist/update/$(basename "$DMG" .dmg).md"
  .build/artifacts/sparkle/Sparkle/bin/generate_appcast --account 0ld3r --embed-release-notes --maximum-deltas 0 \
    --download-url-prefix "https://github.com/0ld3r/Wardflare/releases/download/v$VERSION/" dist/update
  grep -c 'sparkle:edSignature=' dist/update/appcast.xml >/dev/null || fail "the update is not signed"
  mv dist/update/appcast.xml dist/
  rm -r dist/update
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

CASK="$TAP/Casks/wardflare.rb"
if [ -f "$CASK" ]; then
  sed -i '' -e "s/^  version \".*\"/  version \"$VERSION\"/" -e "s/^  sha256 \".*\"/  sha256 \"$SHA\"/" "$CASK"
  echo "Updated $CASK"
fi

cat <<NEXT

To publish:
  git tag v$VERSION && git push origin v$VERSION
  gh release create v$VERSION "$DMG" "$DMG.sha256" dist/appcast.xml --title "Wardflare $VERSION" --notes-file dist/notes.md
  git -C "$TAP" commit -am "wardflare $VERSION" && git -C "$TAP" push
NEXT
