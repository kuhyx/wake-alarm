#!/bin/bash
# ============================================================================
# Write the 07:00 switch file once, as root: tomorrow's date, never again.
#
# Installed to /usr/local/lib/wake-alarm/ and run through sudo -n by
# wake_alarm._seven_latch the first time the PC resolves a phone alarm at
# 07:00 or earlier. earned_time.seven_from() reads the file: from that date
# the PC shutdown ceiling is 22:00 (kuhy, 2026-12-13). Takes no arguments, so
# the user can only ever set "tomorrow", and an existing file is never
# touched, so the switch cannot be pushed later through this helper.
# ============================================================================

set -euo pipefail

readonly SWITCH_DIR="/etc/wake-alarm"
readonly SWITCH_FILE="$SWITCH_DIR/seven_from"

if [[ $# -ne 0 ]]; then
    echo "usage: $0 (no arguments)" >&2
    exit 2
fi
if [[ -e $SWITCH_FILE || -L $SWITCH_FILE ]]; then
    exit 0
fi

umask 022
install -d -m 0755 "$SWITCH_DIR"
tmp="$(mktemp "$SWITCH_DIR/.seven_from.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
date -d tomorrow +%F >"$tmp"
chmod 0644 "$tmp"
# -n: a file that appeared meanwhile wins; this one is dropped by the trap.
mv -n "$tmp" "$SWITCH_FILE"
logger -t wake-alarm-seven "07:00 switch latched: $(cat "$SWITCH_FILE")"
