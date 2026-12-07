#!/bin/bash
# ============================================================================
# run-ramp-graph.sh -- open the ramp graph on this PC (the Linux desktop build
# of phone_app). Builds the Linux release bundle first when there is none,
# then runs it.
#
# The desktop signs in to Firebase with the registered Desktop OAuth client.
# A local build reads that client from ~/.config/crdt-sync/desktop_client.json
# (the Google "installed" JSON) and bakes it in with --dart-define-from-file,
# through a private temp file so the secret is never on a command line.
# With no such file the build still works and the screen says
# "Desktop sign-in not configured".
#
# Does not touch install.sh, adds no .desktop entry and no autostart.
#
# Usage: scripts/run-ramp-graph.sh [--rebuild]
#   --rebuild  build the bundle again even if one exists
# Requires: flutter (the .fvmrc pin when fvm is present), jq, GTK 3 dev
#           packages for the first build.
# ============================================================================

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$REPO_DIR/phone_app"
BUNDLE="$APP_DIR/build/linux/x64/release/bundle/wake_alarm_sync"
CLIENT_JSON="${CRDT_SYNC_DESKTOP_CLIENT:-$HOME/.config/crdt-sync/desktop_client.json}"

rebuild=0
case "${1:-}" in
    --rebuild) rebuild=1 ;;
    "") ;;
    *) echo "Usage: $0 [--rebuild]" >&2; exit 2 ;;
esac

tmp=""
trap 'rm -f "${tmp:-}"' EXIT

build_bundle() {
    # shellcheck source=pinned_flutter.sh
    source "$REPO_DIR/scripts/pinned_flutter.sh"
    use_pinned_flutter "$REPO_DIR"
    local -a defines=()
    if [[ -f "$CLIENT_JSON" ]]; then
        tmp="$(mktemp)"
        chmod 600 "$tmp"
        jq '(.installed // .web) | {
                DESKTOP_CLIENT_ID: .client_id,
                DESKTOP_CLIENT_SECRET: .client_secret
            }' "$CLIENT_JSON" >"$tmp"
        defines=(--dart-define-from-file="$tmp")
    else
        echo "Note: no $CLIENT_JSON; desktop sign-in will be off." >&2
    fi
    (cd "$APP_DIR" && flutter build linux --release "${defines[@]}")
    rm -f "$tmp"
}

if [[ $rebuild -eq 1 || ! -x "$BUNDLE" ]]; then
    build_bundle
fi
exec "$BUNDLE"
