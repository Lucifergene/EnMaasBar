#!/bin/bash
set -euo pipefail
umask 077

# Reads the reporting key from ENMAAS_REPORTING_KEY_FILE,
# defaulting to ~/.config/enmaas-menubar/reporting-key. Never touches Keychain.
# Exits 2 when the key file is missing or empty.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PROBE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/enmaas-live-smoke.XXXXXX")"
trap 'rm -f "$PROBE_DIR/probe" && rmdir "$PROBE_DIR"' EXIT

swiftc -swift-version 6 -package-name EnMaaSMenuBar "$ROOT"/Sources/EnMaaSCore/*.swift \
  "$ROOT/scripts/live-reporting-smoke.swift" -o "$PROBE_DIR/probe"
"$PROBE_DIR/probe"
