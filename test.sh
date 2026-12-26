#!/bin/bash
# Checks the command parser and the permission rules.
set -euo pipefail
cd "$(dirname "$0")"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
swiftc -swift-version 5 -parse-as-library Sources/CommandParser.swift Sources/Permissions.swift Sources/Routines.swift Tests/ParserTests.swift -o "$OUT/tests"
"$OUT/tests"
