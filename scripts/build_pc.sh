#!/bin/bash
# Builds the PC side in Dart: FOLDER/wake_alarm, with a verb for each job.
# Does nothing when FOLDER already holds the build of these sources.
# WAKE_ALARM_BUILD=skip: take the program that is there (the VM guest of
# scripts/vmbox has no Dart SDK, and gets it from the host).
# Usage: scripts/build_pc.sh [FOLDER]
set -euo pipefail
out="$(realpath -m "${1:-$HOME/.local/lib/wake_alarm}")"
cd "$(dirname "${BASH_SOURCE[0]}")/.."

if [[ "${WAKE_ALARM_BUILD:-}" == skip ]]; then
    "$out/wake_alarm" --help > /dev/null
    echo "build_pc: took $out/wake_alarm as it is"
    exit 0
fi

tree=""
if [[ -z "$(git status --porcelain -- packages)" ]]; then
    tree="$(git rev-parse HEAD:packages)"
fi
if [[ -n "$tree" && "$(cat "$out/source_tree" 2> /dev/null)" == "$tree" ]] &&
    "$out/wake_alarm" --help > /dev/null 2>&1; then
    echo "build_pc: $out is up to date"
    exit 0
fi

(cd packages/wake_alarm_pc && dart pub get --enforce-lockfile)
# By a rename, so that the timer of each minute always finds a whole program.
mkdir -p "$out"
new="$(mktemp "$out/.wake_alarm.XXXXXX")"
trap 'rm -f "$new"' EXIT
(cd packages/wake_alarm_pc && dart compile exe bin/wake_alarm.dart -o "$new")
chmod 755 "$new"
"$new" --help > /dev/null
rm -f "$out/source_tree"
mv "$new" "$out/wake_alarm"
trap - EXIT
if [[ -n "$tree" ]]; then echo "$tree" > "$out/source_tree"; fi
echo "build_pc: $out/wake_alarm is the PC side of $(git rev-parse --short HEAD)"
