#!/usr/bin/env bash
# Print the deploy as separate commands, one per line, each under 60 s. The no-limit runner (todoImplementer,
# CLAUDE.md `deploy-steps`) runs each line as its own step; scripts/deploy.sh does the same in one go.
# It runs in the runner's own worktree, so every command names the live checkout.
set -euo pipefail
readonly LIVE="${WAKE_ALARM_LIVE_REPO:-$HOME/src/wake-alarm}"
readonly PHONE_DEPLOY="${PHONE_DEPLOY:-$HOME/.claude/scripts/phone_deploy.sh}"
printf '%s\n' "git -C $LIVE pull --ff-only && $LIVE/scripts/deploy.sh --desktop-only"
# The store builds for about 85 s: `start` begins that and waits 45 s at most, `install` joins it.
for stage in prep start install; do
    printf '%s\n' "$PHONE_DEPLOY $LIVE/phone_app --release --stage $stage"
done
