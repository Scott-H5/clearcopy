#!/bin/bash
# Checks the log audit (LogAudit.swift): how a file's records are matched to
# the log, and what applying them would change, on made-up contacts.
set -euo pipefail
cd "$(dirname "$0")/.."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
xcrun swiftc Sources/Activity/*.swift Sources/App/EscapeWindow.swift -swift-version 5 Sources/Model/*.swift \
  Sources/Import/*.swift Sources/Export/*.swift Sources/Lookup/Countries.swift \
  tools/audit-check/main.swift -o "$WORK/check" 2>&1 | grep -v "warning:" || true
"$WORK/check"
