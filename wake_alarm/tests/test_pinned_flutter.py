"""scripts/pinned_flutter.sh finds the pinned SDK whichever way fvm names its folder."""

from __future__ import annotations

import json
import os
from pathlib import Path
import shutil
import subprocess

import pytest

SCRIPT = Path(__file__).parents[2] / "scripts" / "pinned_flutter.sh"
USE = 'source "$1" && use_pinned_flutter "$2" && command -v flutter'


def _program(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(f"#!/bin/bash\n{text}\n")
    path.chmod(0o755)


def _use(
    tmp_path: Path, context: dict[str, object]
) -> subprocess.CompletedProcess[str]:
    """Pin 1.2.3 in a repo, with an fvm that answers `context`, and look flutter up."""
    (tmp_path / ".fvmrc").write_text('{"flutter": "1.2.3"}')
    answer = json.dumps({"context": context})
    _program(tmp_path / "bin" / "fvm", f"echo '{answer}'")
    _program(tmp_path / "fvm" / "versions" / "1.2.3" / "bin" / "flutter", "")
    bash = shutil.which("bash")
    assert bash is not None
    return subprocess.run(
        [bash, "-c", USE, "-", str(SCRIPT), str(tmp_path)],
        env={**os.environ, "PATH": f"{tmp_path / 'bin'}:{os.environ['PATH']}"},
        capture_output=True,
        text=True,
        check=False,
    )


@pytest.mark.parametrize("version", ["4.4", "older"])
def test_finds_the_pinned_sdk(tmp_path: Path, version: str) -> None:
    fvm = tmp_path / "fvm"
    context: dict[str, object] = (
        {"versionsCachePath": str(fvm / "versions")}
        if version == "4.4"
        else {"config": {"cachePath": str(fvm)}}
    )
    done = _use(tmp_path, context)
    assert done.returncode == 0, done.stderr
    assert done.stdout.strip() == str(fvm / "versions/1.2.3/bin/flutter")


def test_says_so_when_fvm_names_no_folder(tmp_path: Path) -> None:
    done = _use(tmp_path, {})
    assert done.returncode == 1
    assert "fvm reported no cache path" in done.stderr
