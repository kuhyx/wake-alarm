"""The morning session as a block in the i3 status bar.

``_session_strip`` decides *what* there is to show (signature, date, outcome,
cutoff); this module only hands that text to the bar. The bar's
``morning_session`` block (testsAndMisc,
``linux_configuration/i3blocks/morning_session.sh``) prints the first line of
``BAR_FILE``, or nothing when there is no such file.

``BAR_FILE`` sits in ``wake-alarm-strip.service``'s ``RuntimeDirectory=``, which
systemd removes whenever the service stops, so even a killed service leaves no
old dots behind: the block looks again every 30 s without a signal.
"""

from __future__ import annotations

from contextlib import suppress
from itertools import count
import os
from pathlib import Path
import signal
import time
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from collections.abc import Callable

    from gatelock.corner_strip import StripContent

PROC = Path("/proc")
BAR_PROCESS = "i3blocks"
# The number is the block's `signal=` in the i3blocks config.
BAR_SIGNAL = signal.SIGRTMIN + 13
BAR_FILE = (
    Path(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}")
    / "wake-alarm-strip"
    / "bar"
)
# Without the block's script a running bar would show nothing at all.
BLOCK_SCRIPT = Path.home() / ".config" / "i3blocks" / "morning_session.sh"

TICK_SECONDS = 1.0
# Walking /proc every second would be waste; a bar rarely comes or goes.
BAR_CHECK_TICKS = 5


def _sleep(seconds: float) -> None:
    """Wait between two looks at the file (a test seam)."""
    time.sleep(seconds)


def _kill(pid: int, signum: int) -> None:
    """Signal one bar process (a test seam)."""
    os.kill(pid, signum)


def _bar_pids() -> list[int]:
    """This user's i3blocks processes."""
    pids: list[int] = []
    for comm in PROC.glob("[0-9]*/comm"):
        # A process may end between the listing and the read.
        with suppress(OSError):
            if comm.read_text().strip() != BAR_PROCESS:
                continue
            if comm.stat().st_uid == os.getuid():
                pids.append(int(comm.parent.name))
    return pids


def bar_running() -> bool:
    """Whether a status bar that has the morning-session block is running."""
    return BLOCK_SCRIPT.exists() and bool(_bar_pids())


def _redraw() -> None:
    """Ask the bar to run the block now."""
    for pid in _bar_pids():
        with suppress(ProcessLookupError):
            _kill(pid, BAR_SIGNAL)


def _publish(content: StripContent) -> None:
    """Put ``content`` in the bar, on one line."""
    text = " ".join(part for part in (content.title, *content.lines) if part)
    BAR_FILE.parent.mkdir(parents=True, exist_ok=True)
    part_file = BAR_FILE.with_suffix(".part")
    part_file.write_text(f"{text}\n")
    part_file.replace(BAR_FILE)
    _redraw()


def _clear() -> None:
    """Hide the block."""
    BAR_FILE.unlink(missing_ok=True)
    _redraw()


def show_in_bar(supply: Callable[[], StripContent | None]) -> None:
    """Show ``supply()`` in the bar until it returns None or the bar goes away.

    The file is rewritten and the bar signalled only when the text changes.
    """
    shown: StripContent | None = None
    try:
        for tick in count(1):
            content = supply()
            if content is None:
                return
            if content != shown:
                _publish(content)
                shown = content
            _sleep(TICK_SECONDS)
            if tick % BAR_CHECK_TICKS == 0 and not bar_running():
                return
    finally:
        _clear()
