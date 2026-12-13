"""Latch the 07:00 switch the first time the phone's alarm reaches 07:00.

kuhy, 2026-12-13: once the ramp first rings at 07:00, the PC shutdown ceiling
drops from 22:30 to 22:00 (``earned_time.seven_from``) and the ramp walks on
down to 06:00. The ceiling reads a root-owned switch file; this module only
asks the root helper (``scripts/pc/seven_latch.sh``, via ``sudo -n``) to write
it. The helper always writes tomorrow's date and never overwrites, so the
switch is a no-same-day-cut, one-way latch.

Only an alarm that came from the phone counts (``remote`` or ``cache``): the
08:00 fallback can never reach 07:00 anyway, and a stale value must not latch.
Runs on every trigger tick; with the file present it costs one ``stat``.
"""

from __future__ import annotations

import logging
from pathlib import Path
import subprocess
from typing import TYPE_CHECKING, Final

if TYPE_CHECKING:
    from collections.abc import Callable

    from wake_alarm._sync import Alarm

_logger = logging.getLogger(__name__)

SEVEN_MINUTES: Final = 7 * 60
SWITCH_FILE: Final = Path("/etc/wake-alarm/seven_from")
HELPER: Final = "/usr/local/lib/wake-alarm/seven_latch.sh"
LATCH_CMD: Final = ("/usr/bin/sudo", "-n", HELPER)
_PHONE_SOURCES: Final = frozenset({"remote", "cache"})
_TIMEOUT_S: Final = 15


def reached_seven(alarm: Alarm) -> bool:
    """Whether ``alarm`` is the phone's and rings at 07:00 or earlier."""
    return (
        alarm.source in _PHONE_SOURCES
        and alarm.hour * 60 + alarm.minute <= SEVEN_MINUTES
    )


def maybe_latch(
    alarm: Alarm,
    *,
    switch_file: Path | None = None,
    run: Callable[..., object] | None = None,
) -> bool:
    """Ask the root helper to write the switch file; True when it was asked.

    ``switch_file`` and ``run`` default to :data:`SWITCH_FILE` and
    ``subprocess.run``, looked up at call time so tests can redirect them.
    Never raises: a failed helper is logged and retried on the next tick.
    """
    path = SWITCH_FILE if switch_file is None else switch_file
    if not reached_seven(alarm) or path.exists():
        return False
    runner = subprocess.run if run is None else run
    try:
        runner(LATCH_CMD, check=True, timeout=_TIMEOUT_S, capture_output=True)
    except OSError, subprocess.SubprocessError:
        _logger.exception("Alarm %s reached 07:00 but the latch failed", alarm)
        return False
    _logger.warning(
        "Alarm %s reached 07:00: shutdown ceiling 22:00 from tomorrow", alarm
    )
    return True
