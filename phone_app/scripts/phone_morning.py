#!/usr/bin/env python3
"""Help with the morning on the physical phone, over adb, touching no data.

For a Pixel running the store build. It never installs, boots, roots, writes a
harness file or rings. The emulator harness (``emu_walk.sh``, ``emu_morning.py``)
needs the probe build for that: it replaces the phone's NFC tags, plants a
passphrase and rings on launch.

Here the ring and the walk are real: you ring the alarm, tap the real tags and
walk. This script reads the phone's log and types what the screen asks for:

    scripts/phone_morning.py status          # challenges logged, session started
    scripts/phone_morning.py answer          # type each question's answer as it comes
    scripts/phone_morning.py energy 3        # tap energy chip 1-5
    scripts/phone_morning.py weight 72.4     # type a weight and submit
    scripts/phone_morning.py shot out.png    # screenshot

``--serial`` defaults to the connected Pixel 6a.
"""

from __future__ import annotations

import argparse
from pathlib import Path
import sys
import time

from emu_morning import last_answer, log_text, screenshot, session_started
from emu_screen import tap_energy, type_and_submit

PHONE = "23181JEGR08034:15555"
CHALLENGE = "WakeAlarmRing: challenge kind="
POLL_SECONDS = 3
WAIT_SECONDS = 900
MAX_ANSWERS = 8


def status(serial: str) -> None:
    """Says how many challenges the ring has logged and whether the session started."""
    text = log_text(serial, None)
    sys.stdout.write(
        f"challenges logged: {text.count(CHALLENGE)}; "
        f"session started: {session_started(serial, None)}\n"
    )


def answer_all(serial: str, wait: float) -> None:
    """Types each challenge's answer as the ring logs it, until the session starts.

    Only challenges logged after this starts are answered. An answer is typed
    once per challenge, and a wrong one just logs the next challenge.
    """
    answered = log_text(serial, None).count(CHALLENGE)
    typed = 0
    deadline = time.monotonic() + wait
    while time.monotonic() < deadline:
        if typed and session_started(serial, None):
            sys.stdout.write("session started\n")
            return
        logged = log_text(serial, None).count(CHALLENGE)
        if logged > answered:
            if typed >= MAX_ANSWERS:
                msg = f"still ringing after {MAX_ANSWERS} answers"
                raise SystemExit(msg)
            text = last_answer(serial, None)
            if text is None:
                msg = "a challenge is logged but has no answer"
                raise SystemExit(msg)
            type_and_submit(serial, text)
            answered = logged
            typed += 1
            sys.stdout.write(f"typed answer {typed}\n")
            sys.stdout.flush()
        time.sleep(POLL_SECONDS)
    msg = f"no challenge logged within {wait:.0f} s"
    raise SystemExit(msg)


def main(argv: list[str]) -> int:
    """CLI entry."""
    parser = argparse.ArgumentParser(description=__doc__.split("\n", maxsplit=1)[0])
    parser.add_argument("--serial", default=PHONE)
    sub = parser.add_subparsers(dest="cmd", required=True)
    sub.add_parser("status")
    sub.add_parser("answer").add_argument(
        "--wait",
        type=float,
        default=WAIT_SECONDS,
        help="seconds to wait for the ring's first question",
    )
    sub.add_parser("energy").add_argument("level", type=int, choices=range(1, 6))
    sub.add_parser("weight").add_argument("kg")
    sub.add_parser("shot").add_argument("path", type=Path)
    args = parser.parse_args(argv)
    if args.cmd == "status":
        status(args.serial)
    elif args.cmd == "answer":
        answer_all(args.serial, args.wait)
    elif args.cmd == "energy":
        tap_energy(args.serial, args.level)
    elif args.cmd == "weight":
        type_and_submit(args.serial, args.kg)
    elif args.cmd == "shot":
        screenshot(args.serial, args.path)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
