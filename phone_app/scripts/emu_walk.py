#!/usr/bin/env python3
"""Walk the morning session's legs on an emulator, with nobody walking.

``emu_morning.py`` fakes the step count with a file, so it never runs the
phone's own counting. Here ``emu_walk/VirtualWalker.java`` adds a virtual step
detector to the emulator, and everything after it is real: SensorService,
StepCounter.kt, the method channel and the walk button. Each leg gets 99 steps,
which must not pass it, and then one more, which must.

Run it through ``emu_walk.sh``, which builds, boots and cleans up.
"""

from __future__ import annotations

import argparse
from pathlib import Path
import re
import subprocess
import sys
import time
from typing import TYPE_CHECKING

from emu_adb import ADB, adb, adb_text
from emu_morning import FILES, PACKAGE, dismiss, launch
from emu_screen import tap_energy, type_and_submit

if TYPE_CHECKING:
    from collections.abc import Callable

DEX = "/data/local/tmp/walker.dex"
SHOT = "/data/local/tmp/walk.png"
SHELL = "com.android.shell"
MAC = "aa:bb:cc:dd:ee:01"
PROFILE = "android.app.role.COMPANION_DEVICE_APP_STREAMING"
NEEDED = 100
BUTTON_X = "540"
# The button polls the count every 2 s: a leg still open after this stays open.
SETTLE_SECONDS = 3
PASS_SECONDS = 10
RING_SECONDS = 60
BUTTON_SECONDS = 20
# The shower leg opens 8 minutes after the bathroom leg (showerMin).
SHOWER_SECONDS = 8 * 60 + 1
PASSED = "tag=backup:"


class Walker:
    """The virtual step sensor and display, for as long as this object lives."""

    def __init__(self, serial: str) -> None:
        """Starts the helper and reads which display it made."""
        self._serial = serial
        shell = f"CLASSPATH={DEX} app_process / VirtualWalker {association(serial)}"
        self._process = subprocess.Popen(
            [ADB, "-s", serial, "shell", shell],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
        )
        self.display = self._read("DISPLAY ")

    def _read(self, prefix: str) -> str:
        """The rest of the next line that starts with [prefix]."""
        for line in self._process.stdout or ():
            if line.startswith(prefix):
                return line.removeprefix(prefix).strip()
        msg = f"the virtual walker ended before it said {prefix!r}; see logcat"
        raise SystemExit(msg)

    def do(self, word: str) -> int:
        """Sends one command and waits until it is done."""
        if self._process.stdin:
            self._process.stdin.write(f"{word}\n")
            self._process.stdin.flush()
        return int(self._read(f"DONE {word} "))

    def shot(self, folder: Path | None, name: str) -> None:
        """Saves the walker's display as [name].png, when [folder] is given."""
        if folder is None:
            return
        self.do("shot")
        (folder / f"{name}.png").write_bytes(adb(self._serial, "exec-out", "cat", SHOT))

    def close(self) -> None:
        """Ends the helper, and with it the sensor and the display."""
        if self._process.stdin:
            self._process.stdin.close()
        self._process.wait(timeout=20)


def association(serial: str) -> str:
    """The shell's companion association, which a virtual device needs."""
    pattern = rf"mId=(\d+), mUserId=0, mPackageName='{SHELL}'"
    companion = ("shell", "cmd", "companiondevice", "associate", "0")
    for _ in range(2):
        found = re.search(
            pattern, adb_text(serial, "shell", "dumpsys", "companiondevice")
        )
        if found:
            return found[1]
        adb(serial, *companion, SHELL, MAC, PROFILE, "true")
        time.sleep(1)
    msg = "the emulator refused the companion association"
    raise SystemExit(msg)


def passed_legs(serial: str) -> int:
    """How many legs a walk has passed, from the app's own log."""
    return adb_text(serial, "logcat", "-d", "-s", "flutter").count(PASSED)


def wait_for(what: str, seconds: float, ready: Callable[[], bool]) -> None:
    """Polls [ready] until it is true; ends the run after [seconds]."""
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if ready():
            return
        time.sleep(1)
    msg = f"FAILED: no {what} after {seconds:.0f} s"
    raise SystemExit(msg)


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
    if passed_legs(serial) != leg - 1:
        msg = f"FAILED: leg {leg} passed on fewer than {NEEDED} steps"
        raise SystemExit(msg)
    walker.do("1")
    wait_for(
        f"pass of leg {leg} on {NEEDED} steps",
        PASS_SECONDS,
        lambda: passed_legs(serial) == leg,
    )
    walker.shot(shots, f"leg{leg}-{NEEDED}")
    sys.stdout.write(f"leg {leg}: open at {NEEDED - 1} steps, passed at {NEEDED}\n")
    sys.stdout.flush()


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
        for leg in range(1, args.legs + 1):
            walk_leg(args.serial, walker, leg, args.shots)
            if leg == 1:
                skip_shower(args.serial)
    finally:
        walker.close()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
