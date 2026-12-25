"""How far from home an away morning was: "not at home" is not "not in Warsaw".

The phone's ``away`` event only says it is not at home, which a night across
the street also is. Its ``detail`` carries the distance when the phone took a
fix ("266 km from home"), but a foreign Wi-Fi answers first and leaves only
"on X, not the home Wi-Fi". Such a morning takes the newest distance measured
since the last morning at home: the same trip, one night later.
"""

from __future__ import annotations

import re
from typing import TYPE_CHECKING

from wake_alarm._constants import FAR_FROM_HOME_KM
from wake_alarm._enforcement_records import parse_instant, text

if TYPE_CHECKING:
    from collections.abc import Iterable

    from wake_alarm._enforcement_records import PhoneEvent

# Written by home_presence.dart (``_readableDistance``).
_DISTANCE = re.compile(r"\b(\d+) (km|m) from home\b")


def _km(detail: object) -> float | None:
    found = _DISTANCE.search(text(detail))
    if found is None:
        return None
    return int(found[1]) / (1 if found[2] == "km" else 1000)


def km_from_home(events: Iterable[PhoneEvent], day: str) -> float | None:
    """Distance from home on the away morning ``day``; None when never measured.

    A morning at home is a ``dismissed`` on a date without ``away``. Nothing
    measured before the last one counts: that was another trip.
    """
    events = tuple(events)
    away = [(text(e.data.get("date")), e) for e in events if e.kind == "away"]
    away_dates = {date for date, _ in away}
    if day not in away_dates:
        return None
    ups = (parse_instant(e.at) for e in events if e.kind == "dismissed")
    up_dates = {at.date().isoformat() for at in ups if at is not None}
    last_home = max((d for d in up_dates - away_dates if d < day), default="")
    measured = [
        (date, event.at, km)
        for date, event in away
        if last_home < date <= day and (km := _km(event.data.get("detail"))) is not None
    ]
    return max(measured)[2] if measured else None


def is_far(events: Iterable[PhoneEvent], day: str) -> bool:
    """Whether ``day``'s away morning was outside Warsaw. Unknown is no."""
    km = km_from_home(events, day)
    return km is not None and km > FAR_FROM_HOME_KM
