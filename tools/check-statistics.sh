#!/bin/bash
# Checks the statistics counting, goals and export (Statistics.swift, Goals.swift,
# StatisticsExport.swift) on made-up contacts.
set -euo pipefail
cd "$(dirname "$0")/.."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
xcrun swiftc Sources/Activity/*.swift Sources/App/EscapeWindow.swift -swift-version 5 Sources/Model/*.swift \
  Sources/Import/*.swift Sources/Export/*.swift Sources/Lookup/Countries.swift \
  tools/statistics-check/main.swift -o "$WORK/check" 2>&1 | grep -v "warning:" || true
"$WORK/check"
