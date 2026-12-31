#!/usr/bin/env bash
set -euo pipefail

companion_bin=$1
source_dir=$2
work_dir=$(mktemp -d "${TMPDIR:-/tmp}/enmaas-companion-smoke.XXXXXX")
export XDG_RUNTIME_DIR="$work_dir"
stub=$work_dir/enmaas
ready_log=$work_dir/ready.log
setup_log=$work_dir/setup.log

printf '%s\n' '#!/bin/sh' > "$stub"
printf '%s\n' 'case "$*" in' >> "$stub"
printf '%s\n' '*--platform\ enmaas)' >> "$stub"
printf '%s\n' '    if [ "$ENMAAS_TEST_MODE" = setup ]; then exit 2; fi' >> "$stub"
printf '%s\n' '    cat <<JSON' >> "$stub"
printf '%s\n' '{"costBasis":"estimate","dataThrough":"2026-12-30","period":{"end":"2026-12-31","start":"2026-12-01"},"refreshedAt":"2026-12-31T12:00:00Z","requests":7,"spendUSD":"12.34","state":"ready","totalTokens":890,"version":1}' >> "$stub"
printf '%s\n' 'JSON' >> "$stub"
printf '%s\n' '    ;;' >> "$stub"
printf '%s\n' '*--platform\ cursor)' >> "$stub"
printf '%s\n' '    cat <<JSON' >> "$stub"
printf '%s\n' '{"costBasis":"reported_cost","dataThrough":"2026-12-31","period":{"end":"2026-12-31","start":"2026-12-28"},"platform":"cursor","refreshedAt":"2026-12-31T12:00:00Z","requests":2,"spendUSD":"1.25","state":"ready","totalTokens":30,"version":1}' >> "$stub"
printf '%s\n' 'JSON' >> "$stub"
printf '%s\n' '    ;;' >> "$stub"
printf '%s\n' '*--platform\ openai)' >> "$stub"
printf '%s\n' '    cat <<JSON' >> "$stub"
printf '%s\n' '{"costBasis":"reported_usage_charges","dataThrough":"2026-12-30","period":{"end":"2026-12-30","start":"2026-12-28"},"platform":"openai","refreshedAt":"2026-12-31T12:00:00Z","requests":12,"spendUSD":null,"state":"ready","totalTokens":150,"version":1}' >> "$stub"
printf '%s\n' 'JSON' >> "$stub"
printf '%s\n' '    ;;' >> "$stub"
printf '%s\n' '*--platform\ chatgpt-enterprise)' >> "$stub"
printf '%s\n' '    cat <<JSON' >> "$stub"
printf '%s\n' '{"costBasis":"reported_usage_charges","dataThrough":"2026-12-31","period":{"end":"2026-12-31","start":"2026-12-01"},"platform":"chatgpt-enterprise","refreshedAt":"2026-12-31T12:00:00Z","requests":0,"spendUSD":null,"state":"empty","totalTokens":0,"version":1}' >> "$stub"
printf '%s\n' 'JSON' >> "$stub"
printf '%s\n' '    ;;' >> "$stub"
printf '%s\n' '*--platform\ openai-cyber)' >> "$stub"
printf '%s\n' '    cat <<JSON' >> "$stub"
printf '%s\n' '{"costBasis":"reported_usage_charges","dataThrough":"2026-12-31","period":{"end":"2026-12-31","start":"2026-12-01"},"platform":"openai-cyber","refreshedAt":"2026-12-31T12:00:00Z","requests":3,"spendUSD":"2.00","state":"partial","totalTokens":40,"version":1}' >> "$stub"
printf '%s\n' 'JSON' >> "$stub"
printf '%s\n' '    ;;' >> "$stub"
printf '%s\n' '*--platform\ anthropic)' >> "$stub"
printf '%s\n' '    cat <<JSON' >> "$stub"
printf '%s\n' '{"costBasis":"reported_cost","dataThrough":"2026-12-30","period":null,"platform":"anthropic","refreshedAt":"2026-12-31T12:00:00Z","requests":3,"spendUSD":"3.75","state":"partial","totalTokens":70,"version":1}' >> "$stub"
printf '%s\n' 'JSON' >> "$stub"
printf '%s\n' '    ;;' >> "$stub"
printf '%s\n' 'esac' >> "$stub"
chmod 700 "$stub"

set +e
QT_QPA_PLATFORM=offscreen ENMAAS_TEST_MODE=ready ENMAAS_CLI="$stub" \
    "$companion_bin" --once > "$ready_log" 2>&1
ready_status=$?

QT_QPA_PLATFORM=offscreen ENMAAS_TEST_MODE=setup ENMAAS_CLI="$stub" \
    "$companion_bin" --once > "$setup_log" 2>&1
setup_status=$?
set -e

grep -F 'state=ready' "$ready_log" > /dev/null
grep -F 'spend=USD 12.34' "$ready_log" > /dev/null
grep -F 'data_through=2026-12-30' "$ready_log" > /dev/null
grep -F 'platform_state=openai:ready' "$ready_log" > /dev/null
grep -F 'platform_state=chatgpt-enterprise:empty' "$ready_log" > /dev/null
grep -F 'state=needs_setup' "$setup_log" > /dev/null
grep -F 'run enmaas login' "$setup_log" > /dev/null

if [ "$ready_status" -ne 0 ] || [ "$setup_status" -ne 2 ]; then
    echo "Unexpected smoke exit statuses: ready=$ready_status setup=$setup_status" >&2
    exit 1
fi
if pgrep -f "$stub status" > /dev/null; then
    echo "A stub enmaas process remained after smoke exit" >&2
    exit 1
fi

printf '%s\n' 'Headless companion smoke passed'
rm -f "$stub" "$ready_log" "$setup_log"
rmdir "$work_dir"
