#!/bin/bash
# Help a live morning session from the PC when an NFC tag is dead.
#
#   scripts/phone_session_tap.sh desk             pass the desk leg, no tag
#   scripts/phone_session_tap.sh desk 043edfb3    make that tag the desk tag
#
# Rooms: bathroom, wardrobe, desk. Leg order and the shower floor still hold.
# A new tag's id shows in the log line this prints after you tap it.
# ADB_SERIAL picks the phone (USB serial, or its Wi-Fi address).
set -euo pipefail

usage() { echo "usage: $0 bathroom|wardrobe|desk [tag-id]" >&2; exit 2; }

slot="${1:-}"
tag="${2:-}"
[[ $slot =~ ^(bathroom|wardrobe|desk)$ ]] || usage
[[ $tag =~ ^([0-9a-f]{8,20})?$ ]] || usage
serial="${ADB_SERIAL:-$(adb devices | awk '/^23181JEGR08034.*device$/ {print $1; exit}')}"
[[ -n $serial ]] || { echo "phone not reachable over adb" >&2; exit 1; }

word="backup:$slot"
extra=(--es slot "$slot")
if [[ -n $tag ]]; then
    word="register:$slot:$tag"
    extra+=(--es tag "$tag")
fi
session_log() { adb -s "$serial" logcat -d -s flutter:I | grep "WakeAlarmSession: tag=" || true; }

# Opens the live session if the app is closed; harmless when it is open.
adb -s "$serial" shell am start -n com.kuhy.wake_alarm_sync/.MainActivity >/dev/null
sleep 4
before="$(session_log | grep -c "tag=$word " || true)"
adb -s "$serial" shell am broadcast -a com.kuhy.wake_alarm_sync.PC_TAP "${extra[@]}" >/dev/null
sleep 2
session_log | tail -3
[[ $(session_log | grep -c "tag=$word " || true) -gt $before ]] \
    || { echo "the app did not answer: no live session?" >&2; exit 1; }
