#!/usr/bin/env bash
# SessionStart: if this repo tracks an Android app and adb reports a phone in
# the 'device' state, add its serial and model to the session context.
# Prints nothing otherwise (no Android app, no adb, no phone, or adb too slow).

cd "${CLAUDE_PROJECT_DIR:-.}" 2>/dev/null || exit 0

# Only repos that track an Android app manifest.
git ls-files -- '*src/main/AndroidManifest.xml' 2>/dev/null | grep -q . || exit 0

command -v adb >/dev/null 2>&1 || exit 0

# 1-second cap on adb. Only the 'device' state counts: unauthorized and
# offline devices are not usable, so they are not reported.
devices=$(timeout 1 adb devices -l 2>/dev/null | awk '
  $2 == "device" {
    model = "unknown"
    for (i = 3; i <= NF; i++) if ($i ~ /^model:/) model = substr($i, 7)
    gsub(/_/, " ", model)
    printf "- serial %s, model %s\n", $1, model
  }')

[ -n "$devices" ] || exit 0

printf 'Android device connected via adb (from adb devices -l):\n%s\n' "$devices"
