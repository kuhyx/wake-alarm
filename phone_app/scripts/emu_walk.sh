#!/bin/bash
# Test the ring's walk and the walk button end to end with nobody walking.
#
# Builds the probe app from a copy of the working tree, boots a throwaway
# emulator, gives it a virtual step sensor and walks the ring and the session's
# legs through the app's real step counter (emu_walk.py says what is checked). The
# build runs beside the boot, and is skipped when the app has not changed.
#
# Usage: emu_walk.sh [--legs 1-4] [--shots DIR]   (default: all four legs)
#   WAKE_AVD   the emulator to boot (default pixel6a_api36; needs API 35+)
#   WAKE_PORT  its console port (default 5600)
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly HERE
ROOT="$(cd "$HERE/../.." && pwd)"
readonly ROOT
readonly SDK="${ANDROID_HOME:-$HOME/sdk/foss-android-sdk}"
readonly AVD="${WAKE_AVD:-pixel6a_api36}"
readonly PORT="${WAKE_PORT:-5600}"
readonly SERIAL="emulator-$PORT"
readonly UNIT="wa-walk-emu-$$"
# Kept between runs, for the incremental build.
readonly WORK="${TMPDIR:-/var/tmp}/wa-emu-walk"
readonly APP="$WORK/phone_app"
readonly APK="$APP/build/app/outputs/flutter-apk/app-release.apk"
readonly GRADLE=android/app/build.gradle.kts
# The probe build. Its args are the cache key: an APK built with other args is rebuilt.
readonly -a BUILD=(build apk --release -t lib/main_session_probe.dart --dart-define=WAKE_SYNC_EMULATOR=http://10.0.2.2:9000)
readonly BUILD_KEY="${BUILD[*]}"

cleanup() { systemctl --user stop "$UNIT" 2>/dev/null || true; }
trap cleanup EXIT

log() { printf 'emu-walk %(%T)T: %s\n' -1 "$1" >&2; }

on_device() { adb -s "$SERIAL" "$@"; }

# Exits 0 when the copy already matches the tree and holds a finished build.
sync_copy() {
    local changed
    mkdir -p "$APP/android/app"
    changed="$(rsync -a --delete --itemize-changes --exclude .dart_tool --exclude .gradle \
        --exclude ephemeral --exclude local.properties --exclude /build --exclude /scripts \
        --exclude /test --exclude "/$GRADLE" "$ROOT/phone_app/" "$APP/" | grep -v '^\.d' || true)"
    # A release build leaves the emulator's x86_64 libraries out; the copy keeps them.
    sed 's|, "lib/x86_64/\*\*"||' "$ROOT/phone_app/$GRADLE" >"$WORK/gradle.new"
    if ! cmp -s "$WORK/gradle.new" "$APP/$GRADLE"; then
        cp "$WORK/gradle.new" "$APP/$GRADLE"
        changed+=gradle
    fi
    [[ -z "$changed" && "$(cat "$WORK/built" 2>/dev/null)" == "$BUILD_KEY" && -f "$APK" ]]
}

build_app() {
    if sync_copy; then
        log "the app has not changed, so its last build is used"
        return
    fi
    rm -f "$WORK/built"
    (cd "$APP" && flutter "${BUILD[@]}") \
        >"$WORK/build.log" 2>&1 || { tail -20 "$WORK/build.log" >&2; exit 1; }
    printf '%s\n' "$BUILD_KEY" >"$WORK/built"
}

# build-tools' own d8 is too old for a new android.jar; cmdline-tools has a current one.
build_walker() {
    local jar
    jar="$(find "$SDK/platforms" -path '*android-3[5-9]/android.jar' | sort -V | head -1)"
    rm -rf "$WORK/dex"
    mkdir -p "$WORK/dex"
    javac -nowarn --release 17 -cp "$jar" -d "$WORK/dex" "$HERE/emu_walk/VirtualWalker.java" 2>"$WORK/javac.log" ||
        { cat "$WORK/javac.log" >&2; exit 1; }
    java -cp "$SDK/cmdline-tools/latest/lib/r8.jar" com.android.tools.r8.D8 \
        --min-api 35 --lib "$jar" --output "$WORK/dex" "$WORK"/dex/*.class
}

start_emulator() {
    if on_device get-state >/dev/null 2>&1; then
        log "$SERIAL is already running; set WAKE_PORT to a free one"
        exit 1
    fi
    systemd-run --user --collect --quiet --unit="$UNIT" -p RuntimeMaxSec=1800 \
        --slice=todoimpl-side.slice --setenv=ANDROID_SDK_ROOT="$SDK" --setenv=ANDROID_HOME="$SDK" \
        "$SDK/emulator/emulator" -avd "$AVD" -read-only -port "$PORT" -no-window -no-audio \
        -gpu swiftshader_indirect -no-snapshot -no-boot-anim -memory 2048
}

wait_for_boot() {
    local _
    for _ in $(seq 360); do
        if [[ "$(on_device shell getprop sys.boot_completed 2>/dev/null)" == 1* ]]; then
            return
        fi
        sleep 0.5
    done
    log "the emulator did not boot in 3 minutes"
    exit 1
}

main() {
    mkdir -p "$WORK"
    exec 9>"$WORK/lock"
    flock -n 9 || { log "another run is using $WORK"; exit 1; }
    log "booting $AVD and building the app"
    start_emulator 9>&-
    build_app 9>&- &
    local app=$!
    build_walker
    wait "$app"
    wait_for_boot
    log "installing"
    on_device install -r -g "$APK" >/dev/null
    on_device push "$WORK/dex/classes.dex" /data/local/tmp/walker.dex >/dev/null
    log "walking"
    python3 "$HERE/emu_walk.py" --serial "$SERIAL" "$@"
}

main "$@"
