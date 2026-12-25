"""Merge the v2 enforcement fields across every device's ``alarm.json``.

Pure: ``(device_id, raw_json)`` pairs in -- the same list
``_sync_transport.fetch_firebase_logs`` returns and ``_session_payload``
reads -- one :class:`EnforcementView` out. Every field is a crdt_sync
``(value, HLC)`` pair:

* ``ring_started`` and ``stick_state`` describe *now*, so the newest HLC wins
  (``device_id`` breaks an exact tie, so two installs never alternate);
* ``escapes`` and ``phone_events`` are history, so they are the **union**:
  newest-wins on a list would let a reinstalled phone, publishing an empty
  history, erase every escape and event the old install recorded.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import date
import json
import logging
from typing import TYPE_CHECKING, Any

from wake_alarm._alarm_payload import extract_hlc, hlc_instant
from wake_alarm._constants import (
    ESCAPE_HATCH_LAST_DAY,
    ESCAPE_REASON_MIN_CHARS,
    ESCAPES_FIELD,
    FOCUS_OWNER_DEVICE_ID,
    PHONE_EVENTS_FIELD,
    RING_STARTED_FIELD,
    STICK_STATE_FIELD,
)
from wake_alarm._enforcement_records import (
    Escape,
    PhoneEvent,
    RingStarted,
    StickState,
    escape_from,
    parse_instant,
    phone_event_from,
    ring_started_from,
    stick_state_from,
)

if TYPE_CHECKING:
    from collections.abc import Callable
    from datetime import datetime

_logger = logging.getLogger(__name__)


@dataclass(frozen=True)
class EnforcementView:
    """What every device together says about the enforcement fields."""

    ring_started: RingStarted | None = None
    escapes: tuple[Escape, ...] = ()
    stick_state: StickState | None = None
    phone_events: tuple[PhoneEvent, ...] = ()
    # Epoch seconds of the newest dated write on any device; None = undatable.
    last_push: float | None = None

    def ring_started_on(self, day: str) -> bool:
        """Whether the phone's ring screen opened on ``day``."""
        return self.ring_started is not None and self.ring_started.date == day

    def honoured_escapes(self) -> tuple[Escape, ...]:
        """Escapes the PC acts on; see :func:`is_honoured`."""
        return tuple(e for e in self.escapes if is_honoured(e))

    def escape_for(self, day: str) -> Escape | None:
        """The first honoured escape excusing ``day``, or None."""
        return next((e for e in self.honoured_escapes() if e.date == day), None)

    def bypass_on(self, day: str) -> datetime | None:
        """The newest ringing ``bypass`` of ``day``, unless ``dismissed`` after it.

        The PC rings for a bypass until the phone proves the full dismiss
        sequence again, which logs ``dismissed``. ``ring`` false is a ring
        that a restart cut off: the phone goes on quietly or not at all, and
        the PC does not ring for it.
        """
        bypasses = [
            at
            for event in self.phone_events
            if event.kind == "bypass"
            and event.data.get("date") == day
            and event.data.get("ring") is not False
            if (at := parse_instant(event.at)) is not None
        ]
        if not bypasses:
            return None
        newest = max(bypasses)
        dismissed = any(
            event.kind == "dismissed"
            and (at := parse_instant(event.at)) is not None
            and at > newest
            for event in self.phone_events
        )
        return None if dismissed else newest

    def away_on(self, day: str) -> bool:
        """Whether the phone rang on ``day`` and measured it is not at home."""
        return any(
            e.kind == "away" and e.data.get("date") == day for e in self.phone_events
        )

    def dismissed_away_at(self, day: str) -> datetime | None:
        """Up, but elsewhere: the first ``dismissed`` of an ``away`` ``day``."""
        ups = (parse_instant(e.at) for e in self.phone_events if e.kind == "dismissed")
        today = [at for at in ups if at is not None and at.date().isoformat() == day]
        return min(today, default=None) if self.away_on(day) else None

    def notifications_off_since(self, day: str) -> datetime | None:
        """The newest ``notifications`` event of local ``day``, if it says off.

        None when ``day`` has none or the newest says on. An entry whose
        ``enabled`` is not a real bool is skipped, so a malformed event can
        neither start the 21:00 ring nor silence it.
        """
        seen = [
            (at, enabled)
            for event in self.phone_events
            if event.kind == "notifications"
            if isinstance(enabled := event.data.get("enabled"), bool)
            if (at := parse_instant(event.at)) is not None
            if at.date().isoformat() == day
        ]
        if not seen:
            return None
        at, enabled = max(seen)
        return None if enabled else at

    def escaped_dates(self) -> frozenset[str]:
        """Every morning an honoured escape excuses."""
        return frozenset(e.date for e in self.honoured_escapes())


def is_honoured(escape: Escape) -> bool:
    """An escape counts only inside the hatch's life and with a real reason.

    The phone hides the button after ``ESCAPE_HATCH_LAST_DAY`` and refuses a
    short reason; the PC checks both again so a stale or hand-edited record
    cannot cancel a penalty the phone itself would not have excused.
    """
    try:
        day = date.fromisoformat(escape.date)
    except ValueError:
        return False
    return (
        day <= ESCAPE_HATCH_LAST_DAY
        and len(escape.reason.strip()) >= ESCAPE_REASON_MIN_CHARS
    )


def _pair_value(log: dict[str, Any], field: str) -> object:
    """The value half of one ``(value, HLC)`` pair, or None."""
    record = log.get("alarm")
    fields = record.get("fields") if isinstance(record, dict) else None
    pair = fields.get(field) if isinstance(fields, dict) else None
    return pair[0] if isinstance(pair, list) and pair else None


def _newest[T](
    logs: list[tuple[str, dict[str, Any]]],
    field: str,
    build: Callable[[object], T | None],
) -> T | None:
    """The parseable value with the newest ``(HLC, device_id)``, or None."""
    ranked: list[tuple[tuple[str, str], T]] = []
    for device_id, log in logs:
        built = build(_pair_value(log, field))
        if built is not None:
            ranked.append(((extract_hlc(log, field), device_id), built))
    return max(ranked, key=lambda entry: entry[0])[1] if ranked else None


def _union[T](
    logs: list[tuple[str, dict[str, Any]]],
    field: str,
    build: Callable[[object], T | None],
    identity: Callable[[T], str],
) -> tuple[T, ...]:
    """Every parseable list entry across devices, first occurrence wins."""
    seen: set[str] = set()
    merged: list[T] = []
    for _, log in sorted(
        logs, key=lambda entry: extract_hlc(entry[1], field), reverse=True
    ):
        value = _pair_value(log, field)
        for raw in value if isinstance(value, list) else []:
            built = build(raw)
            if built is None or identity(built) in seen:
                continue
            seen.add(identity(built))
            merged.append(built)
    return tuple(merged)


def _event_identity(event: PhoneEvent) -> str:
    """Two devices reporting the same event at the same instant are one."""
    return json.dumps([event.at, event.kind, event.data], sort_keys=True, default=str)


def parse_logs(published: list[tuple[str, str]]) -> list[tuple[str, dict[str, Any]]]:
    """``(device_id, parsed_log)`` for every log that is a JSON object."""
    logs: list[tuple[str, dict[str, Any]]] = []
    for device_id, raw in published:
        try:
            log = json.loads(raw)
        except json.JSONDecodeError:
            _logger.info("Ignoring unparsable enforcement log from %r", device_id)
            continue
        if isinstance(log, dict):
            logs.append((device_id, log))
    return logs


def newest_push(logs: list[tuple[str, dict[str, Any]]]) -> float | None:
    """Epoch seconds of the newest dated HLC of any field on any device.

    Every phone write stamps the field it changed, so the largest instant is
    when the phone last uploaded anything. A stamp that cannot be dated is
    skipped: None means "cannot tell", never "old". focus-owner's writes are
    not the phone's: it publishes exactly when WakeAlarm is uninstalled.
    """
    stamps: list[float] = []
    for device_id, log in logs:
        if device_id == FOCUS_OWNER_DEVICE_ID:
            continue
        record = log.get("alarm")
        fields = record.get("fields") if isinstance(record, dict) else None
        for name in fields if isinstance(fields, dict) else ():
            at = hlc_instant(extract_hlc(log, name))
            if at is not None:
                stamps.append(at)
    return max(stamps, default=None)


def enforcement_view(published: list[tuple[str, str]]) -> EnforcementView:
    """Merge every device's v2 fields into one view."""
    logs = parse_logs(published)
    return EnforcementView(
        last_push=newest_push(logs),
        ring_started=_newest(logs, RING_STARTED_FIELD, ring_started_from),
        escapes=_union(logs, ESCAPES_FIELD, escape_from, lambda e: e.id),
        stick_state=_newest(logs, STICK_STATE_FIELD, stick_state_from),
        phone_events=_union(
            logs, PHONE_EVENTS_FIELD, phone_event_from, _event_identity
        ),
    )
