#!/bin/bash
# Builds Hand.app, installs it in ~/Applications and opens it.
set -euo pipefail
cd "$(dirname "$0")"

# Identifies this version of the code, so Hand can tell whether the folder has something newer.
fingerprint() { cat build.sh Info.plist Icon/AppIcon.icns Sources/*.swift | shasum -a 256 | cut -c1-16; }
if [ "${1:-}" = "--fingerprint" ]; then fingerprint; exit 0; fi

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
plutil -insert HandSource -string "$PWD" "$WORK/Hand.app/Contents/Info.plist"
plutil -insert HandBuild -string "$(fingerprint)" "$WORK/Hand.app/Contents/Info.plist"
xcrun swiftc -Osize -whole-module-optimization -Xlinker -dead_strip -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos13.0" \
    Sources/*.swift -o "$WORK/Hand.app/Contents/MacOS/Hand"
strip -x "$WORK/Hand.app/Contents/MacOS/Hand" # leaves out names only a debugger needs

# With an Apple developer certificate, macOS recognizes a new build as the same app and keeps its permissions.
CERT="$(security find-identity -v -p codesigning 2>/dev/null | awk '/Apple Development|Developer ID Application/ && !found++ { print $2 }' || true)"
if [ -z "$CERT" ] || ! codesign --force --sign "$CERT" "$WORK/Hand.app" 2>/dev/null; then
    codesign --force --sign - "$WORK/Hand.app"
fi
# What macOS uses to decide whether two builds are the same app
identity() { codesign -d -r- "$1" 2>/dev/null | grep designated || true; }
OLD_IDENTITY="$(identity "$APP")"
NEW_IDENTITY="$(identity "$WORK/Hand.app")"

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
# Otherwise macOS treats every build as a new app. Old permissions can then block it without a message, so clear them and ask again.
if [ -z "$NEW_IDENTITY" ] || [ "$OLD_IDENTITY" != "$NEW_IDENTITY" ]; then
    for permission in Accessibility Microphone SpeechRecognition ScreenCapture Reminders Calendar; do
        tccutil reset "$permission" "$ID" >/dev/null 2>&1 || true
    done
    echo "Allow the permissions Hand asks for."
fi
open "$APP"
echo "Installed size: $(du -sh "$APP" | cut -f1)"
echo "Done. Hand is in your menu bar."
