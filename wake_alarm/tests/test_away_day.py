"""A morning away from home: the phone rings there, so the PC stays quiet.

The phone logs ``away`` only when another Wi-Fi or its position said so
(``home_presence.dart``, ``measured``).
"""

from __future__ import annotations

from datetime import datetime, timedelta
import json
from unittest.mock import patch

import pytest

from wake_alarm import _fallback_observe, _session
from wake_alarm._enforcement_payload import EnforcementView
from wake_alarm._enforcement_records import PhoneEvent
from wake_alarm._fallback import describe
from wake_alarm._fallback_observe import observe, remember_final, settled_reason
from wake_alarm._fallback_policy import (
    AWAY,
    NO_SESSION,
    Decision,
    Facts,
    bypass_stop_reason,
    decide,
    stop_reason,
)
from wake_alarm._sync import Alarm
from wake_alarm._workday_penalty import issued_date, maybe_apply, skip_reason

# A Thursday: a stick day.
DAY = "2026-10-01"
A = datetime(2026, 10, 1, 7, 0).astimezone()
LATE = A + timedelta(minutes=20)
MISS: dict[str, object] = {
    "outcome": "none",
    "exempt_until": (A + timedelta(minutes=15)).isoformat(),
}


def _event(kind: str, minutes: float, **data: object) -> PhoneEvent:
    at = (A + timedelta(minutes=minutes)).isoformat()
    return PhoneEvent(at=at, kind=kind, data=data)


AWAY_TODAY = _event("away", 0, date=DAY, detail="12 km from home")


def _published(*events: PhoneEvent) -> list[tuple[str, str]]:
    raw = [{"at": e.at, "kind": e.kind, "data": e.data} for e in events]
    fields = {
        "phone_events": [raw, "h"],
        "ring_started": [{"date": DAY, "at": A.isoformat()}, "h"],
    }
    return [("phone", json.dumps({"alarm": {"fields": fields}}))]


class TestView:
    def test_away_counts_for_its_own_day_only(self) -> None:
        view = EnforcementView(phone_events=(AWAY_TODAY,))
        assert view.away_on(DAY)
        assert not view.away_on("2026-10-02")

    @pytest.mark.parametrize(
        ("events", "up"),
        [
            ((AWAY_TODAY, _event("dismissed", 4)), True),
            ((AWAY_TODAY,), False),
            ((_event("dismissed", 4),), False),
            ((AWAY_TODAY, _event("dismissed", -24 * 60)), False),
            ((AWAY_TODAY, PhoneEvent(at="nope", kind="dismissed", data={})), False),
        ],
    )
    def test_up_away_needs_the_dismiss_of_that_day(
        self, events: tuple[PhoneEvent, ...], *, up: bool
    ) -> None:
        at = EnforcementView(phone_events=events).dismissed_away_at(DAY)
        assert at == (A + timedelta(minutes=4) if up else None)


class TestRing:
    def test_no_session_does_not_ring_an_empty_flat(self) -> None:
        facts = Facts(now=LATE, alarm_at=A, free_day=False, ring_started=True)
        assert decide(facts) == Decision(ring=True, reason=NO_SESSION)
        away = Facts(now=LATE, alarm_at=A, free_day=False, ring_started=True, away=True)
        assert decide(away) == Decision(ring=False, reason=AWAY)
        assert stop_reason(away) == AWAY

    def test_a_bypass_away_does_not_ring_either(self) -> None:
        facts = Facts(now=LATE, alarm_at=A, free_day=False, away=True, bypass_at=A)
        assert decide(facts) == Decision(ring=False, reason=AWAY)
        assert bypass_stop_reason(facts) == AWAY

    def test_away_holds_when_firebase_stops_answering(self) -> None:
        remember_final(DAY, AWAY)
        facts = Facts(
            now=LATE, alarm_at=A, free_day=False, settled=settled_reason(DAY, None)
        )
        assert decide(facts) == Decision(ring=False, reason=AWAY)

    def test_the_phones_event_reaches_the_decision(self) -> None:
        with patch.object(
            _fallback_observe, "get_alarm", return_value=Alarm(7, 0, "cache")
        ):
            away = observe(LATE, sync=False, planted=_published(AWAY_TODAY))
            home = observe(LATE, sync=False, planted=_published())
        assert decide(away.facts) == Decision(ring=False, reason=AWAY)
        assert "away=True" in describe(away, decide(away.facts))
        assert decide(home.facts) == Decision(ring=True, reason=NO_SESSION)


class TestCarrot:
    @pytest.mark.parametrize(
        ("events", "outcome", "until"),
        [
            ((AWAY_TODAY, _event("dismissed", 4)), "away", A.replace(hour=11)),
            # Up at last at 09:31: past the cap a session at home has.
            (
                (AWAY_TODAY, _event("dismissed", 151)),
                "none",
                A + timedelta(minutes=15),
            ),
            ((AWAY_TODAY,), "none", A + timedelta(minutes=15)),
            ((_event("dismissed", 4),), "none", A + timedelta(minutes=15)),
        ],
    )
    def test_up_away_in_time_is_free_until_eleven(
        self, events: tuple[PhoneEvent, ...], outcome: str, until: datetime
    ) -> None:
        with (
            patch.object(_session, "get_alarm", return_value=Alarm(7, 0, "cache")),
            patch.object(
                _session, "fetch_firebase_logs", return_value=_published(*events)
            ),
        ):
            entry = _session.refresh(LATE)
        assert entry is not None
        assert (entry["outcome"], entry["exempt_until"]) == (outcome, until.isoformat())


class TestPenalty:
    def test_up_away_is_no_miss(self) -> None:
        assert skip_reason(MISS, LATE) is None
        assert skip_reason(MISS, LATE, up_away=True) == "dismissed away"
        assert not maybe_apply(MISS, LATE, up_away=True)
        assert issued_date() is None

    @pytest.mark.parametrize(
        ("events", "issued"),
        [
            ((AWAY_TODAY, _event("dismissed", 4)), None),
            # Rang elsewhere and was never dismissed: still a miss.
            ((AWAY_TODAY,), DAY),
            ((_event("dismissed", 4),), DAY),
        ],
    )
    def test_the_refresh_passes_it_on(
        self, events: tuple[PhoneEvent, ...], issued: str | None
    ) -> None:
        published = _published(*events)
        with (
            patch.object(_session, "get_alarm", return_value=Alarm(7, 0, "cache")),
            patch.object(_session, "fetch_firebase_logs", return_value=published),
        ):
            assert _session.refresh(LATE) is not None
        assert issued_date() == issued
