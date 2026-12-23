#!/bin/bash
# ============================================================================
# ci_publish_release.sh -- create a GitHub release with one asset, or add the
# asset to it (release-apk.yml).
#
# The GitHub API answers 5xx now and then (run 48148636697: HTTP 500 on
# releases). Retries; if a failed attempt created the release anyway, only the
# asset upload is repeated.
#
# Usage: scripts/ci_publish_release.sh <tag> <asset> <notes> [gh release create flag...]
# Needs GH_TOKEN and GITHUB_SHA. Exit: 0 published, 1 every attempt failed.
# ============================================================================

set -euo pipefail

main() {
    local tag="$1" asset="$2" notes="$3" attempt
    shift 3
    for attempt in 1 2 3 4 5; do
        if gh release view "$tag" >/dev/null 2>&1; then
            gh release upload "$tag" "$asset" --clobber && return 0
        else
            gh release create "$tag" "$asset" "$@" \
                --target "$GITHUB_SHA" --title "$tag" --notes "$notes" && return 0
        fi
        echo "::warning::release attempt $attempt failed; retrying"
        sleep $((attempt * ${RETRY_SECS:-15}))
    done
    echo "::error::could not publish $tag"
    return 1
}

main "$@"
