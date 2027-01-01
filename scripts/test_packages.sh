#!/bin/bash
# Runs the whole suite of the Dart packages under packages/.
# Usage: scripts/test_packages.sh [NAME...]   no name: all of them
set -euo pipefail

# exit 75 means the build queue is busy: ask again until the tests have run. The
# caller would start from the top, and the place in the queue would be lost.
run() {
    local rc
    while :; do
        rc=0
        "$@" || rc=$?
        ((rc == 75)) || return "$rc"
        sleep 1
    done
}

cd "$(dirname "${BASH_SOURCE[0]}")/../packages"
names=("$@")
if (( ${#names[@]} == 0 )); then names=(*/); fi
for name in "${names[@]%/}"; do
    # A package that this change deleted has no tests.
    [[ -d "$name/test" ]] || continue
    runner=dart
    if grep -q 'sdk: flutter' "$name/pubspec.yaml"; then runner=flutter; fi
    echo "test_packages: $name"
    (cd "$name" && run "$runner" test --reporter=compact)
done
