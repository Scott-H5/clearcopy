#!/bin/bash
# Checks the contact timer's start times (Sources/Model/LogTimer.swift).
set -euo pipefail
cd "$(dirname "$0")/.."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
xcrun swiftc Sources/Model/LogTimer.swift tools/logtimer-check/main.swift -o "$WORK/check" 2>&1 | grep -v "warning:" || true
"$WORK/check"
