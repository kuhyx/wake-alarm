"""Distil the phone's morning session into the PC's signed carrot file.

screen-locker and leetcode-guard defer their locks while the morning is
being earned, but neither may talk to Firebase: wake-alarm is the one reader.
``wake-alarm-session.timer`` runs ``--refresh`` every two minutes through the
morning; each run fetches the phone's logs, picks the newest morning
(``_session_payload``) and rewrites ``MORNING_SESSION_FILE`` as an HMAC-signed
entry that always describes **today**:

* today's session, with ``exempt_until`` signed in when it is live
  (``min(started_at + 90 min, 09:30)``) or completed in time (``11:00``);
* a ``none`` entry when the phone has nothing for today, exempt until the
  alarm plus ``SESSION_NONE_GRACE`` (an ``away`` entry, until 11:00, when it
  was dismissed in time away from home): waking up early is the goal, so the PC
  stays open until the alarm has rung and been dismissed. The entry is also
  what lets a consumer tell "fresh, no session" from "the refresher has not
  run yet" (a PC booted mid-morning) by the date alone.

Consumers apply one rule -- HMAC ok, date is today, ``now < exempt_until`` --
and never re-derive the cutoffs; those live in ``_session_policy``. Dates are
the phone's local day throughout; ``_state._today_str`` is UTC and must not
be used here.

    python -m wake_alarm._session --refresh   # fetch and rewrite the file
    python -m wake_alarm._session --show      # print the verified entry
"""

from __future__ import annotations

import argparse
from datetime import datetime
import json
import logging
import sys
import time
from typing import TYPE_CHECKING

from gatelock.log_integrity import compute_entry_hmac, verify_entry_hmac
from kuhy_credit import credit_line

from wake_alarm._away_place import is_far
from wake_alarm._constants import (
    FALLBACK_ALARM_HOUR,
    MORNING_SESSION_FILE,
    REFRESH_POLL_SECONDS,
    REFRESH_RETRY_SECONDS,
)
from wake_alarm._enforcement_payload import enforcement_view
from wake_alarm._escapes import note_escapes
from wake_alarm._logging_setup import configure_logging
from wake_alarm._session_payload import newest_session
from wake_alarm._session_policy import to_entry
from wake_alarm._sync import get_alarm
from wake_alarm._sync_transport import SignInRefusedError, fetch_firebase_logs
from wake_alarm._workday_penalty import cancel_for_sick_day as _cancel_for_sick_day
from wake_alarm._workday_penalty import maybe_apply as _maybe_apply_workday_penalty

if TYPE_CHECKING:
    from collections.abc import Callable, Mapping

_logger = logging.getLogger(__name__)


def write_entry(entry: dict[str, object]) -> bool:
    """Sign and write ``entry``; False when the disk refused."""
    signature = compute_entry_hmac(entry)
    if signature is not None:
        entry["hmac"] = signature
    else:
        _logger.warning("HMAC key unavailable — writing unsigned morning session")
    try:
        MORNING_SESSION_FILE.parent.mkdir(parents=True, exist_ok=True)
        MORNING_SESSION_FILE.write_text(json.dumps(entry, indent=2))
    except OSError as exc:
        _logger.warning("Could not write %s: %s", MORNING_SESSION_FILE, exc)
        return False
    return True


def read_entry() -> dict[str, object] | None:
    """The file's entry if it exists and its signature verifies, else None."""
    try:
        entry = json.loads(MORNING_SESSION_FILE.read_text())
    except FileNotFoundError:
        return None
    except (OSError, json.JSONDecodeError) as exc:
        _logger.warning("Cannot read %s: %s", MORNING_SESSION_FILE, exc)
        return None
    if not isinstance(entry, dict):
        return None
    if not verify_entry_hmac(entry):
        _logger.warning("Morning session HMAC verification failed")
        return None
    return entry


def _fetch_with_retry(
    sleep: Callable[[float], None], clock: Callable[[], float]
) -> list[tuple[str, str]] | None:
    """``fetch_firebase_logs`` retried every poll interval within the budget.

    A PC booted mid-morning usually has no DNS for its first seconds, and the
    next timer tick is minutes away while consumers are already waiting on the
    file. None once ``REFRESH_RETRY_SECONDS`` have passed, or at once when
    Firebase refuses the sign-in: with an old password on a PC (2026-12-23)
    the retries only earned TOO_MANY_ATTEMPTS_TRY_LATER.
    """
    started = clock()
    while True:
        try:
            published = fetch_firebase_logs(raise_refused=True)
        except SignInRefusedError as exc:
            _logger.warning("Morning session not refreshed, no retry: %s", exc)
            return None
        if published is not None:
            return published
        waited = clock() - started
        if waited + REFRESH_POLL_SECONDS > REFRESH_RETRY_SECONDS:
            _logger.warning(
                "Morning session not refreshed: backend unreadable for %d s "
                "(retried every %d s)",
                REFRESH_RETRY_SECONDS,
                REFRESH_POLL_SECONDS,
            )
            return None
        sleep(REFRESH_POLL_SECONDS)


def refresh(
    now: datetime,
    *,
    sleep: Callable[[float], None] = time.sleep,
    clock: Callable[[], float] = time.monotonic,
) -> dict[str, object] | None:
    """Fetch, select, and rewrite the file; None when the backend was unreadable.

    An unreadable backend is retried for ``REFRESH_RETRY_SECONDS``, then
    leaves the file alone: whatever it says is still the newest thing known,
    and a consumer judges freshness by its date. A penalty issued on a day
    since marked sick is retracted first, once, from the local pool alone, so
    it does not wait on Firebase. ``sleep`` and ``clock`` are seams for tests.
    """
    _cancel_for_sick_day()
    published = _fetch_with_retry(sleep, clock)
    if published is None:
        return None
    today = now.date().isoformat()
    record = newest_session(published)
    if record is not None and record.date != today:
        _logger.info("Newest morning is %s, not today; writing none", record.date)
        record = None
    alarm = get_alarm()
    view = enforcement_view(published)
    up_away_at = view.dismissed_away_at(today)
    entry = to_entry(
        record,
        today=today,
        refreshed_at=now.timestamp(),
        # Same clamp as the trigger: the phone may only move the alarm earlier
        # than the baseline, so a later synced value never widens the grace.
        alarm=min((alarm.hour, alarm.minute), (FALLBACK_ALARM_HOUR, 0)),
        up_away_at=up_away_at,
        far=is_far(view.phone_events, today),
    )
    if not write_entry(entry):
        return None
    # Escapes first: cancelling an escaped day's penalty must not depend on
    # today being a stick day (the escape may arrive the morning after).
    note_escapes(view)
    _maybe_apply_workday_penalty(
        entry,
        now,
        escaped_dates=view.escaped_dates(),
        up_away=up_away_at is not None,
    )
    return entry


def describe(entry: Mapping[str, object], now: datetime) -> str:
    """One line a human can read off ``--show``."""
    until = entry.get("exempt_until")
    if not isinstance(until, str):
        verdict = "no exemption"
    elif now < datetime.fromisoformat(until):
        verdict = f"exempt until {until}"
    else:
        verdict = f"exemption ended {until}"
    workout = entry.get("workout_exempt_until")
    if isinstance(workout, str):
        verdict += f"; workout lock from {workout}"
    return f"{entry.get('date')} {entry.get('outcome')} — {verdict}"


def _parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="PC copy of the phone's morning session",
        epilog=credit_line(),
    )
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument(
        "--refresh", action="store_true", help="fetch and rewrite the file"
    )
    mode.add_argument("--show", action="store_true", help="print the verified file")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    """Entry point; exit 1 when there is nothing verifiable to report."""
    configure_logging(component="session")
    args = _parse_args(sys.argv[1:] if argv is None else argv)
    now = datetime.now().astimezone()
    entry = refresh(now) if args.refresh else read_entry()
    if entry is None:
        sys.stdout.write("no verified morning session\n")
        return 1
    sys.stdout.write(json.dumps(entry, indent=2) + "\n" + describe(entry, now) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
