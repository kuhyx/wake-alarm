#!/bin/bash
# Runs the whole suite of the Dart packages under packages/.
# Usage: scripts/test_packages.sh [NAME...]   no name: all of them
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../packages"
names=("$@")
if (( ${#names[@]} == 0 )); then names=(*/); fi
for name in "${names[@]%/}"; do
    # A package that this change deleted has no tests.
    [[ -d "$name/test" ]] || continue
    runner=dart
    if grep -q 'sdk: flutter' "$name/pubspec.yaml"; then runner=flutter; fi
    echo "test_packages: $name"
    (cd "$name" && "$runner" test --reporter=compact)
done
