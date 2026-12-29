#!/bin/bash
# Runs the built app against a throwaway folder: nothing on this Mac is changed.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="$PWD/build/BackgroundCheck.app/Contents/MacOS/BackgroundCheck"
TRIAL=$(mktemp -d)
trap 'rm -rf "$TRIAL"' EXIT
export BACKGROUNDCHECK_HOME="$TRIAL/data" BACKGROUNDCHECK_SCAN_ROOT="$TRIAL/scan"
AGENTS="$TRIAL/scan/home/Library/LaunchAgents"
mkdir -p "$AGENTS" "$TRIAL/scan/root/Library"

fail() { echo "FAILED: $*" >&2; exit 1; }
item() {
  /usr/libexec/PlistBuddy -c "Add :Label string $1" -c "Add :ProgramArguments array" \
    -c "Add :ProgramArguments:0 string $2" "$AGENTS/$1.plist" >/dev/null
}

"$APP" --check | grep -q "Baseline saved" || fail "no baseline"
[ -z "$("$APP" --check)" ] || fail "changes reported when nothing changed"

item com.example.shell /bin/sh
"$APP" --check | grep -q "added.*com.example.shell" || fail "new startup item not noticed"
grep -q '"severity":2' "$TRIAL/data/changes.jsonl" || fail "a shell did not rate high"

"$APP" --smoke | grep -q "lastCheck=true" || fail "the app did not start and check"
[ -s build/BackgroundCheck.app/Contents/Resources/LICENSE.txt ] || fail "the license is missing"
codesign --verify --strict --deep build/BackgroundCheck.app || fail "signature"
echo "Smoke test passed on macOS $(sw_vers -productVersion), $(uname -m)"
