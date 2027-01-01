#!/bin/bash
# Which wake_alarm the timers of this PC run: the Dart one (the unit files name
# it) or the Python one, the way back. Both use the same files.
# Usage: scripts/pc_side.sh dart|python|status
# A ring that sounds now goes on; the next tick takes the other one.
set -euo pipefail

readonly UNITS="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
readonly PROGRAM="$HOME/.local/lib/wake_alarm/wake_alarm"
readonly PY=/usr/bin/python3

declare -rA COMMANDS=(
    [wake-alarm-trigger]="_trigger"
    [wake-alarm-session]="_session --refresh"
    [wake-alarm-strip]="_session_strip"
    [wake-alarm-fallback]="_fallback --tick"
    [wake-alarm-rtc]="_rtc --arm"
    [wake-alarm-audit]="_audit"
)

status() {
    local unit
    for unit in "${!COMMANDS[@]}"; do
        # What systemd would start, not what the files should say.
        if [[ "$(systemctl --user show -p ExecStart "$unit.service")" == *"$PROGRAM"* ]]; then
            echo "$unit: dart"
        else
            echo "$unit: python"
        fi
    done | sort
}

case "${1:-}" in
    python)
        "$PY" -c 'import wake_alarm, gatelock, crdt_sync, sickdays, freedays' || {
            echo "pc_side: $PY has no wake_alarm: run install.sh" >&2
            exit 1
        }
        for unit in "${!COMMANDS[@]}"; do
            mkdir -p "$UNITS/$unit.service.d"
            printf '[Service]\nExecStart=\nExecStart=%s -m wake_alarm.%s\n' \
                "$PY" "${COMMANDS[$unit]}" > "$UNITS/$unit.service.d/python.conf"
        done
        systemctl --user daemon-reload
        status
        ;;
    dart)
        "$PROGRAM" --help > /dev/null || {
            echo "pc_side: no program in ${PROGRAM%/*}: run install.sh" >&2
            exit 1
        }
        for unit in "${!COMMANDS[@]}"; do
            rm -f "$UNITS/$unit.service.d/python.conf"
            rmdir --ignore-fail-on-non-empty "$UNITS/$unit.service.d" 2> /dev/null || true
        done
        systemctl --user daemon-reload
        status
        ;;
    status) status ;;
    *)
        echo "usage: scripts/pc_side.sh dart|python|status" >&2
        exit 2
        ;;
esac
