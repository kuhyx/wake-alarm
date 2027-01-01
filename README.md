# The phone wakes you, and `wake_alarm` starts your day

**The phone holds the alarm.**
The `phone_app/` code sets the alarm and rings it.
You stop it with a walk from one NFC tag to a second tag.
Then you solve three challenges.
The Python half of this repo does not wake you now.
It just reads the alarm time that the phone posts.
At that time, it starts the first job of your day: the workout lock.

## You pass these steps to stop the alarm

- The app sets the steps in one strict line.
- You must pass each step.
- The app keeps each step that you pass, for good.

```
tag 1  ->  25 steps  ->  tag 2  ->  3 challenges
```

- Each tag needs its own code and its own room.
- If you add the same code in both slots, the app turns it down.
- The app keeps each right pick that you make.
- So a wrong pick costs you that one try and nothing else.

**The app has one way out, and it keeps that way small.**

- After 5 minutes of rings, the app skips the two tag steps.
- It skips them at once when NFC is off.
- It skips them at once when the app knows less than two tags.
- Then the app asks 6 challenges, not 3.
- The app never skips the walk.
- It then wants 100 steps, not 25.
- The way out has a clear goal.
- A dead tag at 06:00 would leave an alarm that you cannot stop.

**`DOCS-phone-alarm.md`** gives the full facts.
It also lists the flaws that crash the app hard.
It lists the flaws that make the phone skip the ring with no sign.

## The PC half starts the first job of your day

The systemd user timer `wake-alarm-trigger.timer` runs a check each minute.
The check reads the alarm time that the phone posts.
It gets that time through the shared `crdt_sync` path.
At that time, the check starts the `morning-routine.service` job.
That job runs the workout lock.
The check sets a flag once per day.
That flag stops a new start in the rest of the catch-up span.

The PC half does just that.
It has no alarm window, no sound, and no smart plug.
It has no `rtcwake` and no wrap script for `shutdown`.

## These steps install the timer

```bash
bash install.sh      # it installs the timer
bash uninstall.sh    # it drops the timer and all the old parts that woke you
```

`install.sh` builds one program from `packages/wake_alarm_pc`.
It puts the program in `~/.local/lib/wake_alarm`, and the systemd jobs run it.
It also keeps the old Python version.
`scripts/pc_side.sh python` takes you back to it.
`CLAUDE.md` tells you why.
Then the script starts the timer.
It also clears the old parts that an old install left.
Root owns one such part, `/usr/local/bin/shutdown`.
If that part stays, it turns each `shutdown now` into a sleep to disk.
It does that for good.

The check reads the phone alarm with the shared `~/.config/crdt-sync/firebase.json` file.
The check reads the GitHub mirror only as a last step.
The GitHub mirror needs a key with the `repo` scope.
It reads that key from `~/.config/wake_alarm/sync.json` as `{"token": "..."}`.

## These calls show what the timer does

```bash
~/.local/lib/wake_alarm/wake_alarm sync --show        # it shows the alarm time that the PC finds
~/.local/lib/wake_alarm/wake_alarm trigger --dry-run  # it shows what the next tick would do
journalctl --user -fu wake-alarm-trigger.service  # you watch the job live
```

## These steps build and test the code

```bash
python -m venv .venv && .venv/bin/pip install -r requirements.txt
.venv/bin/pre-commit install && .venv/bin/pre-commit install --hook-type pre-push
.venv/bin/python -m pytest wake_alarm/tests/ --cov=wake_alarm --cov-branch --cov-fail-under=100
scripts/test_packages.sh
cd phone_app && flutter test && flutter analyze
```

The `venv` for tests has no `gatelock` tool.
So each Python file that loads `_state` must use `/usr/bin/python3`.
Those files cannot use `.venv/bin/python`.

`CLAUDE.md` gives you more facts:

- It shows the chain of steps that finds the alarm time.
- It shows how this repo ties to the `morning_routine` repo.
- It lists the traps of a real deploy.
