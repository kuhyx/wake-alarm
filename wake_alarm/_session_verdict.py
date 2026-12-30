"""Whether there is a morning to remind of: the signed file and its verdict.

Split out of ``_session_strip.py``: nothing here draws. The sentences it
returns or warns with go to the journal only.
"""

from __future__ import annotations

from datetime import datetime
import json
import logging

from gatelock.corner_strip import StripContent
from gatelock.log_integrity import verify_entry_hmac

from wake_alarm._constants import MORNING_SESSION_FILE
from wake_alarm._strip_pips import pips as _pips

_logger = logging.getLogger(__name__)


class _Once:
    """Warns about a problem once, until a clean read clears it.

    The strip reads the file every second; a file that stays broken for an
    hour must be one journal line, not 3600.
    """

    def __init__(self) -> None:
        self.last: str | None = None

    def warn(self, message: str) -> None:
        """Log ``message`` at warning level unless it was just logged."""
        if message != self.last:
            _logger.warning(message)
            self.last = message

    def clear(self) -> None:
        """A clean read happened: the next problem is news again."""
        self.last = None


_once = _Once()


def read_entry() -> dict[str, object] | None:
    """The file's parsed JSON object, or None. Verification is the caller's."""
    try:
        entry = json.loads(MORNING_SESSION_FILE.read_text())
    except FileNotFoundError:
        return None
    except OSError as exc:
        _once.warn(f"Cannot read {MORNING_SESSION_FILE}: {exc}")
        return None
    except json.JSONDecodeError as exc:
        _once.warn(f"Cannot parse {MORNING_SESSION_FILE}: {exc}")
        return None
    if not isinstance(entry, dict):
        _once.warn(f"{MORNING_SESSION_FILE} is not a JSON object")
        return None
    _once.clear()
    return entry


def _why_not_today(entry: dict[str, object], now: datetime) -> str | None:
    """Why ``entry`` is not a verified, live, in-progress morning; None if it is."""
    if not verify_entry_hmac(entry):
        return "morning session entry is unsigned or tampered"
    if entry.get("date") != now.date().isoformat():
        return f"morning session is dated {entry.get('date')}, not today"
    if entry.get("outcome") != "in_progress":
        return f"morning session outcome is {entry.get('outcome')}"
    return None


def _exempt_until(entry: dict[str, object]) -> datetime | str:
    """The entry's aware ``exempt_until``, or the sentence saying why not."""
    until = entry.get("exempt_until")
    if not isinstance(until, str):
        return "morning session has no exempt_until"
    try:
        parsed = datetime.fromisoformat(until)
    except ValueError:
        return f"morning session exempt_until is unreadable: {until!r}"
    if parsed.tzinfo is None:
        # Guessing its zone would be inventing a carrot the signer never gave.
        return "morning session exempt_until has no timezone"
    return parsed


def verdict_for(entry: dict[str, object] | None, now: datetime) -> StripContent | str:
    """The strip's content, or the sentence saying why there is none."""
    if entry is None:
        return "no morning session file"
    reason = _why_not_today(entry, now)
    if reason is not None:
        return reason
    exempt_until = _exempt_until(entry)
    if isinstance(exempt_until, str):
        return exempt_until
    if now >= exempt_until:
        return f"the exemption ended at {exempt_until.isoformat()}"
    lines: list[str] = []
    step = entry.get("next_step")
    title = _pips(step)
    lines.append(f"◷ {exempt_until.astimezone(now.tzinfo):%H:%M}")
    return StripContent(title, tuple(lines))


def strip_content(
    entry: dict[str, object] | None, now: datetime
) -> StripContent | None:
    """What the strip says for ``entry`` at local ``now``; None shows nothing.

    Something is shown only for a verified entry dated today, still
    ``in_progress``, whose ``exempt_until`` has not passed.
    """
    verdict = verdict_for(entry, now)
    return verdict if isinstance(verdict, StripContent) else None
