#!/bin/bash
# Checks the commands, permission rules, phrases and games.
set -euo pipefail
cd "$(dirname "$0")"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
swiftc -swift-version 5 -parse-as-library Sources/CommandParser.swift Sources/Permissions.swift Sources/Routines.swift Sources/Play.swift Sources/Scenes.swift Sources/When.swift Sources/Copied.swift Sources/Agenda.swift Sources/Ask.swift Sources/ClaudeCode.swift Sources/Tabs.swift Sources/VoiceGate.swift Tests/ParserTests.swift -o "$OUT/tests"
"$OUT/tests"
