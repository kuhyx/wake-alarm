"""The virtual step sensor that ``emu_walk.py`` walks with.

The PC's side of ``emu_walk/VirtualWalker.java``: starts it on the emulator and
sends it one command at a time.
"""

from __future__ import annotations

import re
import subprocess
import time
from typing import TYPE_CHECKING

from emu_adb import ADB, adb, adb_text

if TYPE_CHECKING:
    from pathlib import Path

DEX = "/data/local/tmp/walker.dex"
SHOT = "/data/local/tmp/walk.png"
SHELL = "com.android.shell"
MAC = "aa:bb:cc:dd:ee:01"
PROFILE = "android.app.role.COMPANION_DEVICE_APP_STREAMING"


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
