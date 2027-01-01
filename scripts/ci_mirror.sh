#!/bin/bash
# ============================================================================
# ci_mirror.sh — run the full gates locally, in a clean environment.
#
# Why: the installed pre-commit hook only checks *staged* files, and the local
# dev environment already has every dependency installed. That gap can hide
# missing runtime deps, --all-files lint debt and order-dependent test flakes.
#
# Steps:
#   1. a venv built ONLY from requirements.txt, rebuilt only when
#      requirements.txt changes (hash-gated so later runs stay fast);
#   2. `pre-commit run --all-files`;
#   3. `python -m pytest` inside that clean venv;
#   4. the Dart packages (scripts/test_packages.sh).
#
# Runs on demand (`scripts/check_gate_stamp.sh full`, pre-commit's manual
# stage). It left the pre-push path on 2026-09-20: 10+ minutes per push under
# the resource cap, for work finish_auto.sh had just done.
# ============================================================================

set -euo pipefail

# Requirements file may be overridden (e.g. testsAndMisc uses meta/…).
REQUIREMENTS_FILE="${REQUIREMENTS_FILE:-requirements.txt}"
readonly REQUIREMENTS_FILE

ROOT="$(git rev-parse --show-toplevel)"
readonly ROOT
cd "$ROOT"

readonly VENV_DIR="$ROOT/.ci-mirror-venv"
readonly HASH_FILE="$VENV_DIR/.requirements.sha256"
readonly REQ_PATH="$ROOT/$REQUIREMENTS_FILE"

log() { printf 'ci-mirror: %s\n' "$1" >&2; }

fail() {
    log "FAILED — $1"
    log "The gate is red. Fix the above before pushing."
    exit 1
}

require_file() {
    if [[ ! -f "$REQ_PATH" ]]; then
        fail "requirements file not found: $REQ_PATH"
    fi
}

# Rebuild the venv only when requirements.txt changed since the last build.
ensure_venv() {
    local current stored
    current="$(sha256sum "$REQ_PATH" | cut -d' ' -f1)"
    stored=""
    if [[ -f "$HASH_FILE" ]]; then
        stored="$(cat "$HASH_FILE")"
    fi

    if [[ -x "$VENV_DIR/bin/python" && "$current" == "$stored" ]]; then
        log "venv up to date (requirements.txt unchanged)"
        return
    fi

    log "requirements.txt changed — rebuilding clean venv (fresh install)"
    rm -rf "$VENV_DIR"
    # uv (`uv pip install -r`) rebuilt this
    # venv in 2.1 s where venv + pip took 18.3 s (2026-10-16) -- the largest
    # cold-path cost of `check_gate_stamp.sh full`. pip stays as the fallback.
    if command -v uv >/dev/null 2>&1; then
        # A PATH, not the bare name: `--python python3` let uv prefer an
        # active ~/.venv (3.13) over the python3 the pip path would use.
        uv venv --quiet --python "$(command -v python3)" "$VENV_DIR" \
            || fail "uv venv for the clean venv"
        uv pip install --quiet --python "$VENV_DIR/bin/python" -r "$REQ_PATH" \
            || fail "uv pip install -r $REQUIREMENTS_FILE (a dep may be undeclared)"
        printf '%s' "$current" > "$HASH_FILE"
        log "clean venv ready (uv)"
        return
    fi
    python3 -m venv "$VENV_DIR"
    "$VENV_DIR/bin/python" -m pip install --quiet --upgrade pip \
        || fail "pip self-upgrade in the clean venv"
    "$VENV_DIR/bin/python" -m pip install --quiet -r "$REQ_PATH" \
        || fail "pip install -r $REQUIREMENTS_FILE (a dep may be undeclared)"
    printf '%s' "$current" > "$HASH_FILE"
    log "clean venv ready"
}

run_precommit_all_files() {
    log "pre-commit run --all-files (mirrors the pre-commit workflow)"
    pre-commit run --all-files || fail "pre-commit --all-files"
}

run_pytest_clean_venv() {
    log "pytest in the clean venv (mirrors the Tests workflow)"
    "$VENV_DIR/bin/python" -m pytest "$@" || fail "pytest (clean requirements.txt venv)"
}

main() {
    require_file
    ensure_venv
    run_precommit_all_files
    run_pytest_clean_venv "$@"
    scripts/test_packages.sh || fail "the Dart packages"
    log "all gates passed locally — safe to push"
}

main "$@"
