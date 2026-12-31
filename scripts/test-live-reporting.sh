#!/bin/bash
set -euo pipefail
umask 077

# Uses the bound record for ENMAAS_REPORTING_KEY_FILE, defaulting to
# ~/.config/enmaas-menubar/reporting-key.bound. Never touches Keychain.
# Exits 2 when the connection or file credential is unavailable.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PROBE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/enmaas-live-smoke.XXXXXX")"
trap 'rm -f "$PROBE_DIR/probe" && rmdir "$PROBE_DIR"' EXIT

swiftc -swift-version 6 -package-name EnMaaSMenuBar "$ROOT"/Sources/EnMaaSCore/*.swift \
  "$ROOT/scripts/live-reporting-smoke.swift" -o "$PROBE_DIR/probe"
"$PROBE_DIR/probe"
