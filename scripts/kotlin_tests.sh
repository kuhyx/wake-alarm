#!/bin/bash
# ============================================================================
# kotlin_tests.sh -- the phone app's native unit tests without Gradle.
#
# `./gradlew :app:testDebugUnitTest` configures the whole Android build first
# and downloads its plugins; on a phone hotspot that took 25 minutes and then
# failed (2026-12-24). The tests are plain JUnit, so this compiles the app's
# Kotlin and the tests in one compiler call and runs them. It only reads jars
# that are already on this PC and never touches the network.
#
# Gradle stays the authority on the build itself; the release build runs it.
#
# Usage: scripts/kotlin_tests.sh [TestClass...]   # default: every *Test.kt
# Exit:  0 all passed | 1 a test or the compile failed, or a jar is missing
#        (named on stderr; one Gradle build of any app puts it in ~/.gradle)
# ============================================================================

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly SRC="$REPO_DIR/phone_app/android/app/src"
readonly PACKAGE="com.kuhy.wake_alarm_sync"
readonly GRADLE_JARS="${GRADLE_USER_HOME:-$HOME/.gradle}/caches/modules-2/files-2.1"
readonly SDK="${ANDROID_HOME:-$HOME/sdk/foss-android-sdk}"
WORK="$(mktemp -d)"
readonly WORK
trap 'rm -rf "$WORK"' EXIT

# newest <dir> <name-glob>: the newest version of a file, by version order.
newest() {
    local hit
    hit=$(find -L "$1" -name "$2" ! -name '*sources*' 2>/dev/null | awk -F/ '{print $NF "\t" $0}' | sort -V | tail -1 | cut -f2)
    [[ -n $hit ]] || { echo "kotlin_tests: no $2 below $1" >&2; return 1; }
    printf '%s\n' "$hit"
}

# aar <group> <name-glob>: the classes inside the newest matching .aar.
aar() {
    local file out
    file=$(newest "$GRADLE_JARS/$1" "$2")
    out="$WORK/$(basename "$file" .aar).jar"
    unzip -p "$file" classes.jar >"$out"
    printf '%s\n' "$out"
}

join() { local IFS=:; printf '%s' "$*"; }

main() {
    local kt="$GRADLE_JARS/org.jetbrains.kotlin" compiler std junit hamcrest android libs tests test
    compiler=$(newest "$kt/kotlin-compiler-embeddable" 'kotlin-compiler-embeddable-*.jar')
    std=$(newest "$kt/kotlin-stdlib" 'kotlin-stdlib-[0-9]*.jar')
    local tools
    tools=$(join "$compiler" "$std" \
        "$(newest "$kt/kotlin-script-runtime" '*.jar')" \
        "$(newest "$kt/kotlin-reflect" '*.jar')" \
        "$(newest "$kt/kotlin-daemon-embeddable" '*.jar')" \
        "$(newest "$GRADLE_JARS/org.jetbrains.kotlinx/kotlinx-coroutines-core-jvm" '*.jar')" \
        "$(newest "$GRADLE_JARS/org.jetbrains/annotations" '*.jar')")
    junit=$(newest /usr/share/java 'junit-4*.jar')
    hamcrest=$(newest /usr/share/java 'hamcrest-[0-9]*.jar')
    android=$(newest "$SDK/platforms" 'android.jar')
    libs=$(join "$std" "$android" "$junit" "$hamcrest" \
        "$(newest "$GRADLE_JARS/io.flutter" 'flutter_embedding_release-*.jar')" \
        "$(aar androidx.core 'core-[0-9]*.aar')" \
        "$(aar androidx.activity 'activity-[0-9]*.aar')" \
        "$(newest "$GRADLE_JARS/androidx.lifecycle" 'lifecycle-common-[0-9]*.jar')" \
        "$(aar androidx.lifecycle 'lifecycle-livedata-core-[0-9]*.aar')" \
        "$(aar androidx.camera 'camera-common-[0-9]*.aar')" \
        "$(aar androidx.camera 'camera-core-[0-9]*.aar')" \
        "$(aar androidx.camera 'camera-lifecycle-[0-9]*.aar')" \
        "$(aar androidx.camera 'camera-view-[0-9]*.aar')" \
        "$(newest "$GRADLE_JARS/com.google.guava" 'listenablefuture-1*.jar')" \
        "$(newest "$GRADLE_JARS/org.jspecify" 'jspecify-*.jar')" \
        "$(newest "$GRADLE_JARS/com.google.zxing" 'core-[0-9]*.jar')")

    java -cp "$tools" org.jetbrains.kotlin.cli.jvm.K2JVMCompiler \
        -no-stdlib -no-reflect -nowarn -cp "$libs" -d "$WORK/classes" \
        "$SRC/main/kotlin" "$SRC/test/kotlin" || exit 1

    tests=("$@")
    if [[ ${#tests[@]} -eq 0 ]]; then
        while IFS= read -r test; do tests+=("$(basename "$test" .kt)"); done \
            < <(find "$SRC/test/kotlin" -name '*Test.kt' | sort)
    fi
    java -cp "$WORK/classes:$libs" org.junit.runner.JUnitCore "${tests[@]/#/$PACKAGE.}" \
        | grep -vE '^\s+at (org\.junit|java\.base|jdk\.)'
}

main "$@"
