"""Outside Warsaw the workout lock alone waits until 17:30."""

from __future__ import annotations

from datetime import datetime
import json
from unittest.mock import patch

import pytest

from wake_alarm import _session
from wake_alarm._away_place import is_far, km_from_home
from wake_alarm._enforcement_records import PhoneEvent
from wake_alarm._sync import Alarm

DAY = "2026-12-25"
EVE = "2026-12-24"
WIFI = "on FunBox2, not the home Wi-Fi"


def _away(day: str, detail: object) -> PhoneEvent:
    data = {"date": day, "detail": detail}
    return PhoneEvent(at=f"{day}T07:20:00+01:00", kind="away", data=data)


def _up(day: str) -> PhoneEvent:
    return PhoneEvent(at=f"{day}T07:22:00+01:00", kind="dismissed", data={})


@pytest.mark.parametrize(
    ("events", "km"),
    [
        ((_away(DAY, "266 km from home"),), 266),
        ((_away(DAY, "800 m from home"),), 0.8),
        # Wi-Fi answered: the same trip's last fix.
        ((_away(DAY, WIFI), _up(EVE), _away(EVE, "266 km from home")), 266),
        # Today's own fix beats the older one: back in Warsaw, not at home.
        ((_away(DAY, "9 km from home"), _away(EVE, "266 km from home")), 9),
        # Home in between: another trip.
        ((_away(DAY, WIFI), _up(EVE), _away("2026-12-23", "266 km from home")), None),
        ((_away(DAY, WIFI),), None),
        ((_away(DAY, None),), None),
        # Today is not away at all.
        ((_up(DAY), _away(EVE, "266 km from home")), None),
    ],
)
def test_distance(events: tuple[PhoneEvent, ...], km: float | None) -> None:
    assert km_from_home(events, DAY) == km


@pytest.mark.parametrize(("km", "far"), [(22, False), (25, False), (26, True)])
def test_warsaw_ends_past_25_km(km: int, *, far: bool) -> None:
    assert is_far((_away(DAY, f"{km} km from home"),), DAY) is far


@pytest.mark.parametrize(
    ("detail", "dismissed", "workout"),
    [
        ("266 km from home", True, f"{DAY}T17:30:00"),
        ("9 km from home", True, None),
        ("266 km from home", False, None),
    ],
)
def test_only_the_workout_lock_moves(
    detail: str, workout: str | None, *, dismissed: bool
) -> None:
    events = [_away(DAY, detail), *([_up(DAY)] if dismissed else [])]
    raw = [{"at": e.at, "kind": e.kind, "data": e.data} for e in events]
    logs = [("phone", json.dumps({"alarm": {"fields": {"phone_events": [raw, "h"]}}}))]
    now = datetime.fromisoformat(f"{DAY}T07:40:00").astimezone()
    with (
        patch.object(_session, "get_alarm", return_value=Alarm(7, 0, "cache")),
        patch.object(_session, "fetch_firebase_logs", return_value=logs),
    ):
        entry = _session.refresh(now)
    assert entry is not None
    eleven = datetime.fromisoformat(f"{DAY}T11:00:00").astimezone().isoformat()
    assert (entry["exempt_until"] == eleven) is dismissed
    until = workout and datetime.fromisoformat(workout).astimezone().isoformat()
    assert entry.get("workout_exempt_until") == until
    assert ("workout lock from" in _session.describe(entry, now)) is bool(workout)
