"""The reminder while the morning session is started but not finished.

wake-alarm's signed ``morning_session.json`` makes the lockers stand down
while the morning is live. The screen simply clears, though, and kuhy still
owes the rest of the routine: the locks return at ``exempt_until`` out of
nowhere. This reminder says how far the session is (one pip per leg) and when
the locks return. It is a block in the i3 status bar (``_session_bar``), where
it covers nothing. Only when no status bar runs is it a small always-on-top
box in the top-right corner of the primary output (``gatelock.corner_strip``);
the two swap within a few seconds when a bar starts or stops.

    python -m wake_alarm._session_strip

``wake-alarm-strip.path`` starts it whenever the file is rewritten (every two
minutes through the morning); starting a running service is a no-op. It shows
only while the entry is *signed, dated today, in_progress, and now <
exempt_until*, re-reading the file every second, and exits 0 the moment that
stops being true. While visible it also asks systemd every 30 s to run
``wake-alarm-session.service`` (``_strip_refresh``) so ``next_step`` follows
the phone instead of the two-minute timer.

Fail modes, out loud: nothing to show is exit 0 (normal, logged at info); no
bar and no display or live output is a warning and exit 1, so the unit shows
failed; a missing, unreadable or tampered file shows nothing (the lockers do
not honour it either) and warns once per distinct problem, not once a second.
"""

from __future__ import annotations

from datetime import datetime
from itertools import count
import logging
import sys
import time
import tkinter as tk
from typing import TYPE_CHECKING

from gatelock import LockConfig, enumerate_outputs
from gatelock.corner_strip import StripContent, build_corner_strip, corner_rect

from wake_alarm._logging_setup import configure_logging
from wake_alarm._session_bar import BAR_CHECK_TICKS, bar_running, show_in_bar
from wake_alarm._session_verdict import read_entry, strip_content, verdict_for
from wake_alarm._strip_refresh import Refresher

if TYPE_CHECKING:
    from collections.abc import Callable

_logger = logging.getLogger(__name__)


def _local_now() -> datetime:
    """The current time as an aware local datetime (a test seam)."""
    return datetime.now().astimezone()


def _monotonic() -> float:
    """Seconds on the monotonic clock (a test seam)."""
    return time.monotonic()


def _make_root() -> tk.Tk:
    """A withdrawn Tk root; only the strip's Toplevel is ever visible."""
    root = tk.Tk()
    root.withdraw()
    return root


def _show_strip(
    first: StripContent, supply: Callable[[], StripContent | None]
) -> int | None:
    """Float the strip until ``supply()`` ends or a status bar starts.

    None means "look again": the morning is over, or the bar takes over. An
    int is the exit code: 1 without a usable display, 0 when the window went
    away by itself (the next file rewrite starts the service again).
    """
    try:
        root = _make_root()
    except tk.TclError as exc:
        _logger.warning("Cannot open the display for the strip: %s", exc)
        return 1
    rect = corner_rect(enumerate_outputs(root))
    if rect is None:
        _logger.warning("Cannot place the strip: no live output on this display")
        root.destroy()
        return 1
    strip = build_corner_strip(root, LockConfig(), first, rect=rect)
    ticks = count(1)
    closed: list[bool] = []

    def strip_supply() -> StripContent | None:
        if next(ticks) % BAR_CHECK_TICKS == 0 and bar_running():
            _logger.info("Strip closed: a status bar is running")
            closed.append(True)
            return None
        content = supply()
        if content is None:
            _logger.info("Strip closed: the morning session ended")
            closed.append(True)
        return content

    strip.schedule(strip_supply, on_close=root.quit)
    root.mainloop()
    root.destroy()
    if not closed:
        _logger.info("Strip closed: window gone")
    return None if closed else 0


def main() -> int:
    """Show the reminder while the morning is in progress; 0 when it is over."""
    configure_logging(component="session-strip")
    refresher = Refresher(start=_monotonic())

    def supply() -> StripContent | None:
        current = strip_content(read_entry(), _local_now())
        if current is not None:
            refresher.tick(_monotonic())
        return current

    while True:
        verdict = verdict_for(read_entry(), _local_now())
        if not isinstance(verdict, StripContent):
            _logger.info("Nothing to show: %s", verdict)
            return 0
        if bar_running():
            _logger.info("Showing the morning session in the status bar")
            show_in_bar(supply)
            continue
        code = _show_strip(verdict, supply)
        if code is not None:
            return code


if __name__ == "__main__":
    sys.exit(main())
