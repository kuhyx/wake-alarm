# CLAUDE.md — wake_alarm

## What this does

**The phone is the alarm.** `phone_app/` arms and rings it and gates the
dismissal; the PC half (`packages/wake_alarm_pc`, Dart) only reads the alarm
time the phone published and starts the morning routine at that time. The time is an earned
ramp, 08:00 down to 06:00, owned by the phone alone — **`DOCS-ramp.md`**.

The PC's waking role was deleted on 2026-08-30: no alarm window, no smart
plug, no curtains, no `shutdown` wrapper, no sleep hook. On 2026-10-01 exactly
two pieces came back, because the phone **cannot** ring while powered off: a
**fallback ring** when the phone is silent or no session started, and an
**RTC self-wake** before Tue/Wed/Thu. Plus the stacking phone lockdown and a
temporary escape hatch (until 2026-10-15). All of it, and the data contract
the phone, PC and focus-owner share: **`DOCS-wake-enforcement.md`**. Anything
else from the old PC alarm still needs a reason the phone can't do it.
**Bypasses** (launcher "Pause app" silenced the ring 11-20 and 11-22):
focus-owner pins the enforcement apps, WakeAlarm is a device admin, and a
pause, admin removal, revoked permission or killed ring that gets through is a
miss plus an immediate PC ring: **`DOCS-bypass.md`**.

**The PC half is Dart since 2027-01-01**: one program,
`~/.local/lib/wake_alarm/wake_alarm`, one verb per job (`--help`).
`wake_alarm/` (Python) is only the way back: `scripts/pc_side.sh python` runs
it in all six units, `dart` goes back, `status` says which runs. Both use the
same files, so change a rule or a file format in both, until the Python goes
(from 2027-01-22). `test/*_twin_test.dart` compare the two.

## The dismiss sequence (phone)

```
tag 1  ->  25 steps  ->  tag 2  ->  3 challenges
```

Owned by `phone_app/lib/services/dismiss_gate.dart`. **Strict order, and every
stage latches** — an unknown or out-of-order tag is ignored, never a reset.
`room_proof.dart` answers only "did this one check pass just now"; the
ordering lives in the gate. Keep it that way: the previous version smeared the
decision across `setState` calls and had a real bug where a wrong tap after
passing sent the user back to the start.

- **Two *distinct* tags.** The same id in both slots is refused at
  registration — one tag satisfying both stages removes the walk, which is the
  entire point. Stored as a JSON list under `roomProof.nfcTagIds`; a legacy
  single `roomProof.nfcTagId` migrates into slot 1. **Tags and home location
  sync** (`settings_sync.dart`, `DOCS-phone-reinstall.md`) — a reinstall
  gets them back; do not make either local-only again.
- **Steps** (`requiredSteps = 25`) are counted from ring start, *not*
  re-baselined at tag 1, so walking to tag 1 already banks them and the stage
  passes on its first poll. **With the tags skipped it is 100 steps
  (`requiredStepsNoTags`) and never a timed wait** (2026-12-24); away, walking
  and answering also keep the ring quiet (`ring_quiet.dart`).
- **Answers are cumulative, not consecutive.** A wrong one costs the attempt
  and nothing else.
- **The bypass skips the tags, never the walk.** After
  `DismissGate.bypassAfter` (5 min), or immediately when NFC is off or fewer
  than two distinct tags are registered, the tag stages are skipped and the
  count rises to 6. Jumping straight to the challenges would let someone lie in
  bed for five minutes and answer questions without standing up — weaker than
  the gate this replaced. Do not "simplify" it into that.
- **No challenge may hide its prompt.** The memorise-then-hide kind was
  deleted, not merely unrouted: the ring screen is reached by walking in.

**The dismiss does not end the morning.** Since 2026-09-16 it hands over, in
the same activity, to the silent **morning session**: weigh in → bathroom tag
→ shower → bathroom tag again → wardrobe tag → desk tag. A missed window
(AlarmManager, request code 1003) re-rings; silencing it is the full sequence
again; three re-rings fail the session. Leaving the app is fine: every launch
while the morning is live lands back on the leg (`SessionNotice.kt`). State is
persisted after every change, on wall-clock instants: **`DOCS-morning-session.md`**.

**`HomeScreen.initState` must stay strictly sequential** (`_applyPolicy` →
`_loadSyncState` → `_syncToPc`): run concurrently, the startup publish
captured a null store and **nothing published for three weeks**. Why, the
two deliberately distinct `publish()` failure strings, and everything that is
a hard crash or a silent no-ring: **`DOCS-phone-alarm.md`**. Restarts, no backup app: **`DOCS-ring-restart.md`**.

**Free days.** On a day in the shared pool (`~/src/utils/freedays`) the phone
does not ring: `DailyRing` checks a native cache Dart rewrites after every
mark/release/sync. Picker, cache, fail-closed contract: **`DOCS-free-days.md`**.
Sick days (`~/src/utils/sickdays`, never a free day): phone + pre-alarm sync
**`DOCS-sick-days.md`**, PC **`DOCS-sick-days-pc.md`**.

## Scheduling — a per-minute timer

`wake-alarm-trigger.timer` ticks every minute (`OnCalendar=*:*:00`,
`Persistent=true`) and runs `wake_alarm trigger` (`trigger.dart`) — a short,
stateless check-and-fire. It resolves the alarm via `AlarmSource`, builds
today's fire instant in **local** time, and fires iff `now` is in
`[fire_time, fire_time + TRIGGER_CATCHUP_MINUTES)`. Firing means
`systemctl --user start morning-routine.service`, which runs the workout lock.

**The once-per-day latch is load-bearing.** After a successful start,
`trigger.dart` writes `TriggerLatch.save()` and refuses to fire while
`firedToday` holds (the date is UTC). Without it the routine restarts on every tick for
the rest of the 60-minute window: the unit is `Type=simple`, so a start while
it runs is a no-op, but the moment the workout lock finishes the next tick
relaunches it on top of the user. The latch replaced the alarm's own dismissal
record when `_alarm.py` was deleted; deleting one without adding the other is
a silent regression.

`Persistent=true` plus the 60-minute window also replaced the deleted
systemd-sleep hook: a suspended or just-booted machine still fires.

## Reading the phone's alarm

`lib/src/sync/` is the only reader: `phone_store.dart` fetches (and looks up
the GitHub token), `alarm_source.dart` owns caching and fallback.

- Source of truth: a `crdt_sync` log written by `phone_app/` under
  `wake-alarm-sync/devices-e2e/<device-id>/alarm.json`, at
  `.alarm.fields.alarm_hour[0]` / `.alarm_minute[0]`. Same logical path on both
  backends, so only the transport differs, never the parse.
- **End-to-end encrypted** (since 2026-11-12): fields are sealed with a key
  derived from the shared passphrase (`~/.config/crdt-sync/password` on the
  PC, the keystore + lock icon in Settings on the phone). The PC keeps the
  derived key in `~/.local/state/wake_alarm/e2e-*.key`, as a program started
  each minute cannot derive it each time. No
  or wrong passphrase reads as "nothing published" (cache, then 08:00) —
  never plaintext. diet_guard reads the same prefix for weigh-ins.
- **The Firebase reader discovers device directories; it is not pinned to
  `devices/phone/`.** The phone's device id is migrating from the constant
  `phone` to a per-install uuid; a pinned reader would silently stop seeing
  the alarm and fall back to 08:00, the wrong time. The reader
  lists the device folders, reads every device's `alarm.json`, and picks the
  newest by the hour field's **HLC** (`device_id` breaks exact ties). A payload
  that does not parse is skipped, never allowed to win.
- Payload parsing/ranking lives in `lib/src/phone/` ("what did the phone say").
- **Firebase first, GitHub as the cutover mirror.**
- Firebase config: shared `~/.config/crdt-sync/firebase.json`; the refresh
  token is cached per app, under `wake_alarm`. The config is
  checked **before** anything is constructed, so an unconfigured machine never
  touches the network.
- GitHub token (fallback only): `~/.config/wake_alarm/sync.json` key `token`,
  else diet_guard's raw `~/.config/diet_guard/sync_token` (screen-locker's is no
  longer read: Firebase-only since 2026-10-09). Needs `repo` scope; the repo is
  private, so a token without access returns **404, not 403**.
- Resolution chain: fresh cache (< 5 min) → live fetch → stale
  cache → 08:00. The cache bounds remote reads to ~288/day.
- **A record older than `PUBLISHED_ALARM_MAX_AGE_SECONDS` (14 days) is skipped
  at every step, including the cache.** The check is on when the *phone
  stamped it*, never on when we fetched: the cache is rewritten from the same
  stale record every few minutes, so `fetched_at` is always fresh. That is why
  the winning HLC's instant is carried into the cache's `published_at`. Expiring is safe because
  08:00 is the latest the phone can ever arm. An **undated** record is
  trusted: the GitHub mirror has no per-field HLC, so treating "cannot tell"
  as "too old" would break that backend entirely.
- **Degraded reads log at INFO, not WARNING.** The read runs every minute;
  a loud persistent condition is 1440 journal lines a day. The trigger emits the
  one WARNING that matters: firing *now* on a non-phone time.
- **The morning session is the carrot** (`session_refresh.dart`, `wake-alarm-session.timer`,
  **`DOCS-morning-session-pc.md`**): a completed-in-time morning defers the
  workout and LeetCode locks to 11:00 via one signed file both consumers read.
  Phone-local dates only — never the UTC date of the trigger latch.

## The morning_routine orchestrator lives elsewhere

`morning_routine._orchestrator` (in `testsAndMisc/python_pkg/morning_routine/`)
is what the trigger starts, and it runs one leg: `screen_locker.screen_lock`.

A stale module path there caused a month-long silent production failure
(2026-05-28): the alarm fired and dismissed correctly while the workout lock
crashed on every run.

## Production installation

`scripts/build_pc.sh` compiles the program to `~/.local/lib/wake_alarm/`; a
`git pull` alone changes nothing that runs, so deploy after it. It replaces the
file by a rename, so a tick never meets half a program.

The way back runs `/usr/bin/python`, never a venv: `install.sh` and
`deploy.sh` keep the package installed there (`pip install --user
--break-system-packages -e .`), from the durable clone `~/src/wake-alarm`,
never from `/tmp` or a `git+` URL (a snapshot frozen at that commit).

## Uninstalling

`uninstall.sh`, never `rm -rf` on the repo: it also removes the root ring
unit, the logind power-key drop-in and an RTC alarm we armed, and retires the
old `/usr/local/bin/shutdown` wrapper wherever one survives. `install.sh` calls
`uninstall.sh --retired-only` last, so **`uninstall.sh` is load-bearing for
installing** — renaming or deleting it breaks a fresh install. That call is
non-fatal and gated on `sudo -n`: the cleanup needs root, and a hard failure
would abort an install that had already placed the package and the timer.
**`/etc/sudoers.d/wake-alarm` stays even after a full uninstall:** the RTC
self-wake's `rtcwake` and the root ring unit's `systemctl` lines live there.

## Operational gotchas

- **`wake_state.json` is runtime state, not tracked** (the HMAC-signed
  once-per-day latch). Never commit it; keep it ignored.
- **Tests never see the real home.** Every path comes from `WakeHome`; the
  tests give it a temporary folder (`fakes.dart`, `twin_home.dart`). The Python
  suite redirects `WAKE_STATE_FILE` in `tests/conftest.py`, not per file.

## Commands

- run: n/a: no single entry point; systemd timers (`install.sh`) drive it, inspect with `~/.local/lib/wake_alarm/wake_alarm sync --show`, `... session --show`, `... trigger --dry-run`
- test: `scripts/test_packages.sh && python -m pytest -q wake_alarm/tests/ && cd phone_app && flutter test --reporter=compact`
- nightly: `scripts/nightly.sh`
- test-changed: `scripts/test_changed.sh`
- lint: n/a: dropped (kuhy, 2026-11-27)
- coverage: `.venv/bin/python -m pytest -n 4 -q wake_alarm/tests/ --cov=wake_alarm --cov-branch --cov-report=xml`
- coverage-gaps: `coverage-gaps coverage.xml`
- deploy: `git -C ~/src/wake-alarm pull --ff-only && ~/src/wake-alarm/scripts/deploy.sh` (PC program + health check, then the release APK onto kuhy's app store; `--check`: health check alone; `--build-only`: no release; unit or root-file changes: `bash install.sh`)
- deploy-steps: `bash scripts/deploy_steps.sh`

Other: native unit tests `scripts/kotlin_tests.sh` (no Gradle, no network);
lint gate `pre-commit run --all-files`; live log
`journalctl --user -fu wake-alarm-trigger.service`; `bash install.sh` /
`bash uninstall.sh`; shell/system scripts gate `bash scripts/vmbox/harness.sh`
(disposable Arch VM, **`DOCS-vmbox.md`**); emulator morning
`phone_app/scripts/emu_morning.py`, `emu_walk.sh` (`DOCS-morning-session.md`);
ring the phone via `lib/main_ring_probe.dart` (`DOCS-phone-alarm.md`, a **real**
alarm).

## Do NOT

- Don't point the trigger at anything but `morning-routine.service` (or the
  workout lock never runs), don't remove its once-per-day latch, and don't
  raise the log level of a degraded read.
- Don't let the bypass skip the walk or add a challenge that hides its prompt.
- Don't close the ring screen on dismiss when a session should follow, don't
  add a re-ring cancel beyond the session's own `finishSession`, and don't
  restore a re-ring instant that has passed (BOOT_COMPLETED replays on launch).
- Don't make `HomeScreen.initState` concurrent again; keep `publish()`'s two failure messages.
- Don't date a record by when the PC fetched it, and don't let a consumer of
  `morning_session.json` re-derive the 09:30/11:00 cutoffs or fetch its own copy.
- Don't delete `/etc/sudoers.d/wake-alarm`.
