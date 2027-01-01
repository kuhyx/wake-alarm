#!/bin/bash
# ============================================================================
# deploy.sh -- deploy wake-alarm everywhere it runs: the PC half (the Dart
# program in ~/.local/lib/wake_alarm, driven by the user timers, and the editable
# Python install, which is the way back: scripts/pc_side.sh) and the phone app (release build onto kuhy's app store via
# phone_deploy.sh; the phone installs it from there, so none has to be attached).
#
# CLAUDE.md's deploy line pulls ~/src/wake-alarm first and then runs THIS copy
# from there, so the freshly pulled script is what executes.
#
# Deliberately does NOT run install.sh: it needs interactive sudo (ring unit,
# sudoers, logind drop-in). A unit or root-file change still means a manual
# `bash install.sh`; this script fails if the timers it relies on are not
# enabled and active, so a missing install is a red deploy, not a silent one.
#
# pip is skipped while the live import already resolves to the live
# checkout. The phone step always builds, once, through phone_deploy.sh, which
# checks that the store serves the APK. Exit 48 there: the store itself failed.
#
# Usage: scripts/deploy.sh [--desktop-only | --build-only | --check]
#   --desktop-only  PC half only, no phone step
#   --build-only    PC half, then build the release APK without installing it
#                   (board sessions, which phone_deploy refuses to install from)
#   --check         health checks only: no pull, no install, no build
# Exit: 0 every health check passed, 1 a step failed (named on stderr), or
#       phone_deploy.sh's own exit code is reported in the failure message.
# ============================================================================

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly REPO_DIR
readonly LIVE_REPO="${WAKE_ALARM_LIVE_REPO:-$HOME/src/wake-alarm}"
readonly PROGRAM="$HOME/.local/lib/wake_alarm/wake_alarm"
# The way back runs /usr/bin/python, never a venv.
readonly SYSTEM_PYTHON="${DEPLOY_PYTHON:-/usr/bin/python3}"
readonly PHONE_DEPLOY="${PHONE_DEPLOY:-$HOME/.claude/scripts/phone_deploy.sh}"
readonly PACKAGE="com.kuhy.wake_alarm_sync"
readonly TIMERS=("wake-alarm-trigger.timer" "wake-alarm-session.timer")
# While nobody is home, away mode (~/src/digital-wellbeing) stops the wake timers
# and starts them again at the end of its window.
readonly AWAY_MODE="${AWAY_MODE:-/usr/local/bin/away-mode}"
readonly APK_REL="phone_app/build/app/outputs/flutter-apk/app-release.apk"

log() { printf 'deploy: %s\n' "$1" >&2; }
fail() { printf 'deploy: FAILED [%s] -- %s\n' "$1" "$2" >&2; exit 1; }

# Run from / so a checkout in the cwd can never shadow the live install.
live_python() { (cd / && "$SYSTEM_PYTHON" "$@"); }

update_checkout() {
    log "pulling $LIVE_REPO"
    git -C "$LIVE_REPO" pull --ff-only --quiet || fail pull "git pull --ff-only in $LIVE_REPO"
}

build_program() {
    bash "$LIVE_REPO/scripts/build_pc.sh" "${PROGRAM%/*}" >&2 || fail program "scripts/build_pc.sh"
}

install_package() {
    local file
    file=$(live_python -c 'import wake_alarm; print(wake_alarm.__file__)' 2>/dev/null || true)
    if [[ $file == "$LIVE_REPO/wake_alarm/"* ]] \
        && live_python -c 'import gatelock, crdt_sync, sickdays, freedays' 2>/dev/null; then
        log "editable install already points at $LIVE_REPO"
        return
    fi
    log "installing $LIVE_REPO into the system python (editable)"
    live_python -m pip install --quiet --user --break-system-packages -e "$LIVE_REPO" \
        || fail pip "pip install -e $LIVE_REPO"
}

away_mode_on() { [[ -x $AWAY_MODE ]] && "$AWAY_MODE" active; }

check_timer() {
    local timer="$1"
    systemctl --user is-enabled --quiet "$timer" || fail timers "$timer not enabled (run install.sh)"
    systemctl --user is-active --quiet "$timer" && return
    away_mode_on || fail timers "$timer not active (run install.sh)"
    log "$timer is stopped by away mode, which starts it again at its end; left as it is"
}

check_desktop() {
    local file out timer
    live_python -c 'import wake_alarm, gatelock, crdt_sync, sickdays, freedays' \
        || fail imports "a runtime dependency is missing from $SYSTEM_PYTHON"
    file=$(live_python -c 'import wake_alarm; print(wake_alarm.__file__)')
    [[ $file == "$LIVE_REPO/wake_alarm/"* ]] || fail imports "wake_alarm resolves to $file"
    for timer in "${TIMERS[@]}"; do
        check_timer "$timer"
    done
    out=$("$PROGRAM" trigger --dry-run 2>&1) || fail trigger "trigger --dry-run: $out"
    log "desktop OK: $out"
}

build_apk() {
    local app="$1/phone_app"
    log "phone: release build of $app"
    (cd "$app" && flutter build apk --release) || fail phone-build "flutter build apk --release"
    [[ -s "$1/$APK_REL" ]] || fail phone-build "no APK at $1/$APK_REL"
}

deploy_phone() {
    log "phone: building $PACKAGE for the app store"
    # Its exit code names the failure (34 build, 48 the store failed, ...).
    "$PHONE_DEPLOY" "$LIVE_REPO/phone_app" --release || fail phone "phone_deploy.sh exited $?"
    log "phone OK: $PACKAGE is on the app store"
}

main() {
    local mode="${1:-all}"
    case "$mode" in
        all | --desktop-only | --build-only) ;;
        --check)
            check_desktop
            log "done (check only)"
            return
            ;;
        *) fail usage "unknown option $mode (use --desktop-only, --build-only or --check)" ;;
    esac
    update_checkout
    build_program
    install_package
    check_desktop
    case "$mode" in
        --desktop-only) ;;
        --build-only) build_apk "$REPO_DIR" ;;
        *) deploy_phone ;;
    esac
    log "done"
}

main "$@"
