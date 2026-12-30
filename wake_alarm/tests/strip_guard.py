"""Keeps the morning-session strip and bar block off the real machine.

The strip imported the session path by value; its tick re-reads it every
second, its refresh spawns systemctl, and its warn-once memory must not leak
from one test into the next. The bar half would otherwise find this machine's
real i3blocks and signal it, so ``/proc`` is an empty folder until a test
starts a fake bar.
"""

from __future__ import annotations

from typing import TYPE_CHECKING
from unittest.mock import patch

from wake_alarm import _session_strip, _session_verdict

if TYPE_CHECKING:
    from collections.abc import Callable
    from pathlib import Path


def _no_signal(pid: int, signum: int) -> None:
    """Stand-in for ``os.kill``: an unmocked test fails loudly."""
    msg = f"test tried to send signal {signum} to {pid}"
    raise AssertionError(msg)


def strip_patches(
    tmp_path: Path, no_process: Callable[[list[str]], object]
) -> list[object]:
    """The patches every test runs under."""
    return [
        patch(
            "wake_alarm._session_verdict.MORNING_SESSION_FILE",
            tmp_path / "morning_session.json",
        ),
        patch("wake_alarm._session_verdict._once", _session_verdict._Once()),
        patch("wake_alarm._strip_refresh._popen", no_process),
        patch("wake_alarm._session_bar.PROC", tmp_path / "proc"),
        patch("wake_alarm._session_bar.BAR_FILE", tmp_path / "run" / "bar"),
        patch("wake_alarm._session_bar.BLOCK_SCRIPT", tmp_path / "block.sh"),
        patch("wake_alarm._session_bar._kill", _no_signal),
    ]
