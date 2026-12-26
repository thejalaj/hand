#!/bin/bash
# Builds Hand.app, installs it in ~/Applications and opens it.
set -euo pipefail
cd "$(dirname "$0")"

if ! xcrun --find swiftc >/dev/null 2>&1; then
    echo "Apple's command line tools are missing. Run:  xcode-select --install"
    echo "Then run this script again."
    exit 1
fi

ID=local.hand.voicecontrol
APP="$HOME/Applications/Hand.app"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "Building..."
mkdir -p "$WORK/Hand.app/Contents/MacOS" "$WORK/Hand.app/Contents/Resources"
cp Icon/AppIcon.icns "$WORK/Hand.app/Contents/Resources/"
cp Info.plist "$WORK/Hand.app/Contents/Info.plist"
xcrun swiftc -O -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos13.0" \
    Sources/*.swift -o "$WORK/Hand.app/Contents/MacOS/Hand"
codesign --force --sign - "$WORK/Hand.app"

pkill -x Hand 2>/dev/null || true
# This app used to be called Bolo. Remove that copy so two do not listen at once.
OLD="$HOME/Applications/Bolo.app"
if [ "$(defaults read "$OLD/Contents/Info" CFBundleIdentifier 2>/dev/null)" = "local.bolo.voicecontrol" ]; then
    pkill -x Bolo 2>/dev/null || true
    rm -rf "$OLD"
    tccutil reset All local.bolo.voicecontrol >/dev/null 2>&1 || true
fi
mkdir -p "$HOME/Applications"
rm -rf "$APP"
mv "$WORK/Hand.app" "$APP"
# A new build counts as a new app for Accessibility, so clear the old entry and ask again.
tccutil reset Accessibility "$ID" >/dev/null 2>&1 || true
open "$APP"
echo "Done. Hand is in your menu bar. Allow the three permissions it asks for."
