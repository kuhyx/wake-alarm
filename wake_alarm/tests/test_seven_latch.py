"""The 07:00 latch: asks the root helper once, only for a phone alarm <= 07:00."""

from __future__ import annotations

import subprocess
from typing import TYPE_CHECKING
from unittest.mock import MagicMock, patch

import pytest

from wake_alarm import _seven_latch, _trigger
from wake_alarm._seven_latch import LATCH_CMD, maybe_latch, reached_seven
from wake_alarm._sync import Alarm

if TYPE_CHECKING:
    from pathlib import Path


@pytest.mark.parametrize(
    ("alarm", "reached"),
    [
        (Alarm(7, 0, "remote"), True),
        (Alarm(6, 59, "cache"), True),
        (Alarm(6, 0, "remote"), True),
        (Alarm(7, 1, "remote"), False),
        (Alarm(7, 0, "stale-cache"), False),
        (Alarm(7, 0, "default"), False),
    ],
)
def test_only_a_phone_alarm_at_07_00_counts(alarm: Alarm, *, reached: bool) -> None:
    assert reached_seven(alarm) is reached


def test_latches_through_the_root_helper(tmp_path: Path) -> None:
    run = MagicMock()
    assert maybe_latch(Alarm(7, 0, "remote"), switch_file=tmp_path / "x", run=run)
    run.assert_called_once_with(
        _seven_latch.LATCH_CMD, check=True, timeout=15, capture_output=True
    )


def test_the_real_command_is_sudo_n_on_the_fixed_helper() -> None:
    assert LATCH_CMD == (
        "/usr/bin/sudo",
        "-n",
        "/usr/local/lib/wake-alarm/seven_latch.sh",
    )


def test_an_existing_switch_is_left_alone(tmp_path: Path) -> None:
    switch = tmp_path / "seven_from"
    switch.write_text("2027-01-20\n")
    run = MagicMock()
    assert not maybe_latch(Alarm(6, 50, "remote"), switch_file=switch, run=run)
    run.assert_not_called()


def test_a_later_alarm_asks_nothing(tmp_path: Path) -> None:
    run = MagicMock()
    assert not maybe_latch(Alarm(7, 24, "cache"), switch_file=tmp_path / "x", run=run)
    run.assert_not_called()


@pytest.mark.parametrize(
    "error", [OSError("no sudo"), subprocess.CalledProcessError(1, "sudo")]
)
def test_a_failing_helper_is_logged_not_raised(
    tmp_path: Path, error: Exception
) -> None:
    run = MagicMock(side_effect=error)
    assert not maybe_latch(Alarm(7, 0, "remote"), switch_file=tmp_path / "x", run=run)


def test_defaults_are_read_at_call_time(tmp_path: Path) -> None:
    run = MagicMock()
    with (
        patch.object(_seven_latch, "SWITCH_FILE", tmp_path / "absent"),
        patch("wake_alarm._seven_latch.subprocess.run", run),
    ):
        assert maybe_latch(Alarm(7, 0, "remote"))
    run.assert_called_once()


def test_the_trigger_tick_calls_the_latch() -> None:
    with (
        patch.object(_trigger, "get_alarm", return_value=Alarm(7, 0, "remote")),
        patch.object(_trigger, "_decide", return_value=(False, "ahead")),
        patch.object(_trigger, "maybe_latch") as latch,
        patch.object(_trigger.sys, "argv", ["trigger"]),
    ):
        _trigger.main()
    latch.assert_called_once_with(Alarm(7, 0, "remote"))
