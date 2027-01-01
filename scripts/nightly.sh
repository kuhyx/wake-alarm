#!/bin/bash
# The full checks, run each night on this PC (no GitHub Actions). Every check
# runs even when an earlier one is red; the exit status names the red ones.
# free-days interop uses the installed freedays venv (utils/freedays/install.sh).
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
# Tests must never reach the real desktop (they can change its keyboard options).
unset DISPLAY WAYLAND_DISPLAY XAUTHORITY
failed=()

# exit 75 means the build queue is busy: ask again until the command has run.
check() {
	local name="$1" rc
	shift
	echo "== $name"
	while :; do
		rc=0
		"$@" || rc=$?
		((rc == 75)) || break
	done
	((rc == 0)) || failed+=("$name")
}

app_tests() { (cd phone_app && flutter test --reporter=compact); }
desktop_build() { (cd phone_app && flutter build linux --debug); }

command -v xvfb-run >/dev/null || {
	echo "RED: xvfb-run is missing (the suite builds real Tk windows)" >&2
	exit 1
}
[[ -x .venv/bin/python ]] || uv venv .venv
uv pip install -q --python .venv/bin/python -r requirements.txt
export PATH="$PWD/.venv/bin:$PATH"

check "pre-commit" env SKIP=free-days-interop,dependency-freshness pre-commit run --all-files --show-diff-on-failure
check "pytest" xvfb-run -a python -m pytest -q -p no:sugar
check "Dart packages" scripts/test_packages.sh
check "app tests" app_tests
check "free-days interop" scripts/free_days_interop/check.sh
check "linux desktop build" desktop_build

if ((${#failed[@]})); then
	printf 'RED: %s\n' "${failed[*]}" >&2
	exit 1
fi
echo "all checks green"
