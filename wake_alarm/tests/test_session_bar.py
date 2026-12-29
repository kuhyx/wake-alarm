"""The morning session in the i3 status bar, on a fake /proc and a fake bar."""

from __future__ import annotations

from datetime import timedelta
import os
from pathlib import Path
import signal
from typing import TYPE_CHECKING

from gatelock.corner_strip import StripContent
import pytest

from wake_alarm import _session_bar, _session_strip
from wake_alarm.tests.test_strip_support import NOW, Display, Procs, signed, write

if TYPE_CHECKING:
    from collections.abc import Callable, Iterator

# conftest moves BAR_FILE for every test; the real one is captured at import.
REAL_BAR_FILE = _session_bar.BAR_FILE
SHOWER = "● ◉ ○ ○ ◷ 08:45"


class Bar:
    """A fake i3blocks: a /proc entry, and what the block shows per redraw."""

    def __init__(self) -> None:
        self.signals: list[tuple[int, int]] = []
        self.drawn: list[str] = []
        self.seconds = 0
        self.on_second: Callable[[int], None] = lambda _n: None

    def start(self, pid: int = 41, name: str = "i3blocks") -> None:
        folder = _session_bar.PROC / str(pid)
        folder.mkdir(parents=True)
        (folder / "comm").write_text(f"{name}\n")

    def stop(self, pid: int = 41) -> None:
        (_session_bar.PROC / str(pid) / "comm").unlink()

    def kill(self, pid: int, signum: int) -> None:
        """Do what the block does when the bar gets its signal."""
        self.signals.append((pid, signum))
        path = _session_bar.BAR_FILE
        self.drawn.append(path.read_text().rstrip("\n") if path.exists() else "")

    def sleep(self, _seconds: float) -> None:
        self.seconds += 1
        if self.seconds > 50:  # runaway-loop guard
            msg = "the bar loop never ended"
            raise AssertionError(msg)
        self.on_second(self.seconds)


@pytest.fixture
def bar(monkeypatch: pytest.MonkeyPatch) -> Bar:
    """A bar that has the block, not started yet."""
    fake = Bar()
    _session_bar.BLOCK_SCRIPT.touch()
    monkeypatch.setattr("wake_alarm._session_bar._kill", fake.kill)
    monkeypatch.setattr("wake_alarm._session_bar._sleep", fake.sleep)
    monkeypatch.setattr("wake_alarm._session_strip._local_now", lambda: NOW)
    monkeypatch.setattr("wake_alarm._strip_refresh._popen", Procs())
    return fake


@pytest.fixture
def display() -> Iterator[Display]:
    """A fake Tk world for the fallback strip."""
    fake = Display()
    patches = fake.patches()
    for item in patches:
        item.start()
    yield fake
    for item in patches:
        item.stop()


class TestBarRunning:
    def test_finds_i3blocks(self, bar: Bar) -> None:
        assert not _session_bar.bar_running()
        bar.start()
        assert _session_bar.bar_running()

    def test_other_programs_are_not_a_bar(self, bar: Bar) -> None:
        bar.start(name="i3bar")
        assert not _session_bar.bar_running()

    def test_a_bar_of_another_user_does_not_count(
        self, bar: Bar, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        bar.start()
        other = os.getuid() + 1
        monkeypatch.setattr("wake_alarm._session_bar.os.getuid", lambda: other)
        assert not _session_bar.bar_running()

    def test_a_bar_without_the_block_does_not_count(self, bar: Bar) -> None:
        bar.start()
        _session_bar.BLOCK_SCRIPT.unlink()
        assert not _session_bar.bar_running()


class TestShowInBar:
    def test_draws_only_changes_and_hides_at_the_end(self, bar: Bar) -> None:
        bar.start()
        first = StripContent("◉ ○", ("◷ 08:45",))
        second = StripContent("● ◉", ("◷ 08:45",))
        supplied = iter([first, first, second, None])
        _session_bar.show_in_bar(lambda: next(supplied))
        assert bar.drawn == ["◉ ○ ◷ 08:45", "● ◉ ◷ 08:45", ""]
        assert set(bar.signals) == {(41, signal.SIGRTMIN + 13)}

    def test_no_dots_leaves_the_time_alone(self, bar: Bar) -> None:
        bar.start()
        supplied = iter([StripContent("", ("◷ 08:45",)), None])
        _session_bar.show_in_bar(lambda: next(supplied))
        assert bar.drawn[0] == "◷ 08:45"

    def test_a_crash_hides_the_block_too(self, bar: Bar) -> None:
        bar.start()
        supplied = iter([StripContent("◉", ())])
        with pytest.raises(StopIteration):
            _session_bar.show_in_bar(lambda: next(supplied))
        assert bar.drawn[-1] == ""

    def test_a_bar_that_quits_before_its_signal_is_fine(
        self, bar: Bar, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        bar.start()

        def gone(_pid: int, _signum: int) -> None:
            raise ProcessLookupError

        monkeypatch.setattr("wake_alarm._session_bar._kill", gone)
        supplied = iter([StripContent("◉", ()), None])
        _session_bar.show_in_bar(lambda: next(supplied))
        assert not _session_bar.BAR_FILE.exists()


class TestMain:
    def test_a_running_bar_gets_the_block_and_no_strip(
        self, bar: Bar, display: Display
    ) -> None:
        bar.start()
        write(signed())

        def finish(second: int) -> None:
            if second == 3:
                write(signed(outcome="completed", next_step=None))

        bar.on_second = finish
        assert _session_strip.main() == 0
        assert bar.drawn == [SHOWER, ""]
        assert bar.seconds == 3
        assert display.built == []

    @pytest.mark.parametrize(
        "change", [{"hmac": "0" * 64}, {"date": "2026-11-07"}, {"outcome": "none"}]
    )
    def test_a_bad_file_never_reaches_the_bar(
        self, bar: Bar, display: Display, change: dict[str, object]
    ) -> None:
        bar.start()
        entry = signed(**{k: v for k, v in change.items() if k != "hmac"})
        entry.update({k: v for k, v in change.items() if k == "hmac"})
        write(entry)
        assert _session_strip.main() == 0
        assert bar.drawn == []
        assert display.built == []

    def test_the_block_hides_when_the_exemption_ends(
        self, bar: Bar, display: Display, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        bar.start()
        write(signed())

        def expire(second: int) -> None:
            if second == 2:
                later = NOW + timedelta(minutes=45)
                monkeypatch.setattr(
                    "wake_alarm._session_strip._local_now", lambda: later
                )

        bar.on_second = expire
        assert _session_strip.main() == 0
        assert bar.drawn == [SHOWER, ""]
        assert display.built == []

    def test_a_bar_that_stops_hands_over_to_the_strip(
        self, bar: Bar, display: Display
    ) -> None:
        bar.start()
        write(signed())
        bar.on_second = lambda second: bar.stop() if second == 4 else None

        def finish(tick: int) -> None:
            if tick == 2:
                write(signed(outcome="completed"))

        display.on_tick = finish
        assert _session_strip.main() == 0
        assert bar.seconds == 5
        assert display.built == [StripContent("● ◉ ○ ○", ("◷ 08:45",))]

    def test_a_bar_that_starts_takes_over_from_the_strip(
        self, bar: Bar, display: Display
    ) -> None:
        write(signed())
        display.on_tick = lambda tick: bar.start() if tick == 3 else None

        def finish(second: int) -> None:
            if second == 2:
                write(signed(outcome="completed"))

        bar.on_second = finish
        assert _session_strip.main() == 0
        assert display.ticks == 5
        display.window.destroy.assert_called_once()
        assert bar.drawn == [SHOWER, ""]


def test_the_real_file_is_in_the_units_runtime_directory() -> None:
    """The unit's RuntimeDirectory= is what clears a killed service's file."""
    unit = Path(_session_bar.__file__).parents[1] / "wake-alarm-strip.service"
    assert f"RuntimeDirectory={REAL_BAR_FILE.parent.name}\n" in unit.read_text()
