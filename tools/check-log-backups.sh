#!/bin/bash
# Compiles and runs tools/log-backups-check/main.swift against a temporary
# log folder, then deletes it. Your real log and backups are never touched.
set -euo pipefail
cd "$(dirname "$0")/.."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
xcrun swiftc Sources/Activity/*.swift Sources/App/EscapeWindow.swift -swift-version 5 \
  Sources/Model/Database.swift Sources/Model/LogDatabase.swift Sources/Model/LogBackups.swift \
  Sources/Model/QSO.swift Sources/Model/LogField.swift Sources/Model/Callsign.swift \
  tools/log-backups-check/main.swift -o "$WORK/check"
mkdir "$WORK/data"
"$WORK/check" "$WORK/data"
