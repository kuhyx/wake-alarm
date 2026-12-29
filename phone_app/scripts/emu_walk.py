#!/usr/bin/env python3
"""Walk the ring's walk and the session's legs on an emulator, with nobody walking.

``emu_morning.py`` fakes the step count with a file, so it never runs the
phone's own counting. Here ``emu_walk/VirtualWalker.java`` adds a virtual step
detector to the emulator, and everything after it is real: SensorService,
StepCounter.kt, the method channel, the ring's walk and the walk button. The ring
gets 24 steps, which must not pass its walk, and then one more, which must. Each
leg gets 99 and then one more.

Run it through ``emu_walk.sh``, which builds, boots and cleans up.
"""

from __future__ import annotations

import argparse
from pathlib import Path
import re
import sys
import time
from typing import TYPE_CHECKING

from emu_adb import adb, adb_text
from emu_morning import FILES, PACKAGE, answer_all, dismiss, launch, write_file
from emu_screen import tap_energy, type_and_submit
from emu_walker import Walker

if TYPE_CHECKING:
    from collections.abc import Callable

NEEDED = 100
RING_NEEDED = 25
BUTTON_X = "540"
# The button polls the count every 2 s: a leg still open after this stays open.
SETTLE_SECONDS = 3
PASS_SECONDS = 10
RING_SECONDS = 60
BUTTON_SECONDS = 20
# The shower leg opens 8 minutes after the bathroom leg (showerMin).
SHOWER_SECONDS = 8 * 60 + 1
PASSED = "tag=backup:"
QUESTION = "challenge kind="


def logged(serial: str, words: str) -> int:
    """How many times the app has logged [words]."""
    return adb_text(serial, "logcat", "-d", "-s", "flutter").count(words)


def wait_for(what: str, seconds: float, ready: Callable[[], bool]) -> None:
    """Polls [ready] until it is true; ends the run after [seconds]."""
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if ready():
            return
        time.sleep(1)
    msg = f"FAILED: no {what} after {seconds:.0f} s"
    raise SystemExit(msg)


def report(walk: str, needed: int) -> None:
    """Says that [walk] passed on [needed] steps and not before."""
    sys.stdout.write(f"{walk}: open at {needed - 1} steps, passed at {needed}\n")
    sys.stdout.flush()


def reach_first_leg(serial: str) -> None:
    """Rings, dismisses the ring and weighs in, on the emulator's own screen."""
    adb(serial, "logcat", "-c")
    launch(serial)
    wait_for(
        "ring",
        RING_SECONDS,
        lambda: ".AlarmActivity" in adb_text(serial, "shell", "dumpsys", "window"),
    )
    time.sleep(5)
    dismiss(serial, None)
    # From here on the app must count for itself.
    adb(serial, "shell", "rm", "-f", f"{FILES}/steps")
    tap_energy(serial, 3)
    type_and_submit(serial, "72.4")


def move_app(serial: str, display: str) -> None:
    """Moves the running app to [display], where the step sensor is."""
    activities = adb_text(serial, "shell", "dumpsys", "activity", "activities")
    task = re.search(
        rf"ActivityRecord\{{.*{PACKAGE}/\.AlarmActivity t(\d+)", activities
    )
    if not task:
        msg = "FAILED: the morning is not on screen"
        raise SystemExit(msg)
    adb(serial, "shell", "am", "display", "move-stack", task[1], display)
    time.sleep(3)


def show_tag(serial: str, tag: str) -> None:
    """Shows the app [tag] and waits until it has read it."""
    line = f"FileDrivenScheduler: tag {tag}"
    before = logged(serial, line)
    write_file(serial, "tag", tag)
    wait_for(f"read of tag {tag}", PASS_SECONDS, lambda: logged(serial, line) > before)


def walk_ring(serial: str, walker: Walker, shots: Path | None) -> None:
    """Rings again and does the ring's own walk, between its two tags.

    The first ring opens before the app is on the walker's display, so its count
    has no sensor; this one starts there. The ring asks its first question once
    the walk has passed and tag 2 is read, so a question tells that it passed.
    """
    before = logged(serial, QUESTION)
    # As root: the receiver is not exported. `adb root` would end the walker.
    ring = f"am broadcast -n {PACKAGE}/.AlarmReceiver --es reason rering"
    adb(serial, "shell", f"su 0 {ring}")
    wait_for("re-ring", RING_SECONDS, lambda: logged(serial, "re-ring: ") > 0)
    time.sleep(5)
    show_tag(serial, "ring1")
    walker.do(str(RING_NEEDED - 1))
    time.sleep(SETTLE_SECONDS)
    show_tag(serial, "ring2")
    time.sleep(1)
    walker.shot(shots, f"ring-{RING_NEEDED - 1}")
    if logged(serial, QUESTION) != before:
        msg = f"FAILED: the ring's walk passed on fewer than {RING_NEEDED} steps"
        raise SystemExit(msg)
    walker.do("1")
    time.sleep(SETTLE_SECONDS)
    show_tag(serial, "ring2")
    wait_for("question", PASS_SECONDS, lambda: logged(serial, QUESTION) > before)
    walker.shot(shots, f"ring-{RING_NEEDED}")
    report("ring", RING_NEEDED)
    # The answers are typed on the emulator's own screen.
    move_app(serial, "0")
    answer_all(serial, None)
    move_app(serial, walker.display)


def skip_shower(serial: str) -> None:
    """Moves the emulator's clock past the shower, which the app times by it."""
    adb(serial, "shell", "settings", "put", "global", "auto_time", "0")
    now = int(adb_text(serial, "shell", "date", "+%s"))
    adb(serial, "shell", "su", "0", "date", f"@{now + SHOWER_SECONDS}")


def walk_leg(serial: str, walker: Walker, leg: int, shots: Path | None) -> None:
    """Walks one leg: 99 steps leave it open, the next one passes it."""
    wait_for("walk button", BUTTON_SECONDS, lambda: walker.do("button") > 0)
    row = str(walker.do("button"))
    adb(serial, "shell", "input", "-d", walker.display, "tap", BUTTON_X, row)
    time.sleep(2)
    walker.do(str(NEEDED - 1))
    time.sleep(SETTLE_SECONDS)
    walker.shot(shots, f"leg{leg}-{NEEDED - 1}")
    if logged(serial, PASSED) != leg - 1:
        msg = f"FAILED: leg {leg} passed on fewer than {NEEDED} steps"
        raise SystemExit(msg)
    walker.do("1")
    wait_for(
        f"pass of leg {leg} on {NEEDED} steps",
        PASS_SECONDS,
        lambda: logged(serial, PASSED) == leg,
    )
    walker.shot(shots, f"leg{leg}-{NEEDED}")
    report(f"leg {leg}", NEEDED)


def main(argv: list[str]) -> int:
    """CLI entry."""
    parser = argparse.ArgumentParser(description=__doc__.split("\n", maxsplit=1)[0])
    parser.add_argument("--serial", default="emulator-5600")
    parser.add_argument("--legs", type=int, choices=range(1, 5), default=4)
    parser.add_argument("--shots", type=Path, help="folder for screenshots")
    args = parser.parse_args(argv)
    if not args.serial.startswith("emulator-"):
        parser.error("this drives an emulator only, never the phone")
    reach_first_leg(args.serial)
    walker = Walker(args.serial)
    try:
        move_app(args.serial, walker.display)
        walk_ring(args.serial, walker, args.shots)
        for leg in range(1, args.legs + 1):
            walk_leg(args.serial, walker, leg, args.shots)
            if leg == 1:
                skip_shower(args.serial)
    finally:
        walker.close()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
