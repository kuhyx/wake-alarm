"""Keeps ``morning_session.json`` fresh while the strip or bar block shows it.

Split out of ``_session_strip.py`` (250-line cap). The session timer runs
every two minutes; while kuhy is looking at the reminder, ``next_step`` should
follow the phone faster than that.
"""

from __future__ import annotations

import logging
import subprocess
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from subprocess import Popen

_logger = logging.getLogger(__name__)

REFRESH_EVERY_SECONDS = 30.0
REFRESH_COMMAND = [
    "systemctl",
    "--user",
    "start",
    "--no-block",
    "wake-alarm-session.service",
]


def _popen(cmd: list[str]) -> Popen[bytes]:
    """Start ``cmd`` without waiting for it (a test seam)."""
    return subprocess.Popen(cmd)


class Refresher:
    """Starts wake-alarm-session.service every 30 s, never two at once."""

    def __init__(self, *, start: float) -> None:
        self._due = start + REFRESH_EVERY_SECONDS
        self._proc: Popen[bytes] | None = None

    def tick(self, now: float) -> None:
        """Reap a finished refresh, and start the next one when it is due."""
        if self._proc is not None:
            code = self._proc.poll()
            if code is None:
                return
            if code != 0:
                _logger.warning("the session refresh start exited %d", code)
            self._proc = None
        if now < self._due:
            return
        self._due = now + REFRESH_EVERY_SECONDS
        try:
            self._proc = _popen(REFRESH_COMMAND)
        except OSError as exc:
            _logger.warning("could not start the session refresh: %s", exc)
