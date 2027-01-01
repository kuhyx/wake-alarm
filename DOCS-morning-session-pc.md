# The morning session on the PC — the carrot, and what it costs to skip

Companion to `DOCS-morning-session.md` (the phone side). This is how the
phone's morning turns into "no workout lock, no LeetCode lock" on the PC, and
why an aborted morning turns into neither.

## Why

On 2026-09-19 the alarm rang, the full dismiss ran, the session reached the
bathroom tag — and the phone was powered off. Nothing on the PC noticed: the
phone was publishing every finished session and nothing read it, the
workout-lock "carrot" was a hardcoded 05:00–08:30 window in screen-locker
with no link to getting up, and leetcode-guard locked at login regardless. So
finishing the morning was worth at most 30 minutes, and aborting it cost
nothing. Powering the phone off cannot be prevented (device-owner
provisioning, and a 10 s hardware off still wins); it can be *noticed*.

## The rule

The goal is *waking up*, not reaching a clock. So the PC is open from the
moment it is usable (the night lockdown lifts at 05:00) until the alarm has
rung and been dismissed; the dismiss plus the morning session is the "are
you still up" check, and passing it keeps the PC open until 11:00
(2026-09-20 — the first version only opened at 08:30 and locked someone who
got up at 07:00, the opposite of the point):

| the phone says | `exempt_until` | meaning |
|---|---|---|
| nothing started today (`none`) | **alarm + 15 min** (`SESSION_NONE_GRACE`; alarm = the phone's, clamped to ≤ 08:00 like the trigger) | up early is fine; the phone rings at the alarm, and a dismiss that has not produced a session by then means "not up" |
| rang away from home and dismissed in full by 09:30 (`away`) | **11:00** | there are no tags to walk there, so no session follows; the dismiss is the proof (2026-12-24) |
| the same, outside Warsaw (over 25 km from home, `away_place.dart`) | **11:00**, plus `workout_exempt_until` **17:30** | only the workout lock waits (2026-12-25). No distance today: the trip's last one counts |
| started, not finished (`in_progress`) | `min(started_at + 90 min, 09:30)` | provisional — the legs take ~40 min; relative to the start because an alarm earlier than 08:00 is legal and a fixed 09:30 would hand an aborted 06:15 session three hours |
| `completed`, finished inside that same cutoff | **11:00** | the carrot |
| `completed` *after* the cutoff | none | a phone switched back on at noon completes the legs then; that un-locks nothing |
| `failed` | none | today's ordinary ladder |
| alarm unknown (unconfigured PC) | none | fail closed |

Fail closed: a sync outage, a refresher that is not running, a bad signature
— all read as "no carrot". Nothing here can make a lock *earlier* than today.

## The plumbing

Only wake-alarm reads Firebase.
`wake-alarm-session.timer` runs `wake_alarm session --refresh`.
The locks need the file at 05:00.
It runs each 10 minutes, and from 07:00 to 11:00 each 2 minutes.

1. `phone_store.dart` reads the `alarm.json` of each phone.
2. `session_record.dart` takes the last session by its date.
   It takes a session with an end before a live one.
   It does not use the time stamps.
   A phone can lose the net and leave an old `current_session` there.
3. `session_refresh.dart` signs the session.
   It writes this to `~/.local/state/wake_alarm/morning_session.json`.
   It says `none` if the phone has no session for this day.
   Then he has 15 free minutes after the alarm.
   An old date in the file shows that the job did not run.

Each date means the local day of the phone.
You must not use the date of `wake_state.json` here.
That date can show the day before.

**Consumers apply one predicate**: signature verifies ∧ `date == local today`
∧ `exempt_until` present ∧ `now < exempt_until`. Neither re-derives the
cutoffs, neither imports `crdt_sync`, neither talks to Firebase:

- screen-locker `screen_locker/_morning_session.py` → **the early-bird
  window *is* this carrot** (`EarlyBirdMixin._is_early_bird_time`, since
  2026-09-20; the 05:00–08:30 clock and the extended-to-09:00 reward are
  gone). The `wake_alarm_skip` rung defers and banks the early-bird marker;
  when the carrot ends, the next run tries a phone/RunnerUp workout before
  locking (`early-bird-workout-check.timer` at 09:30:30 and 11:00:30). The
  decision record carries `exempt_until` and `outcome`.
- leetcode-guard `leetcode_guard/_morning_session.py` → `_cli._run_lock`
  returns `EXIT_OK` with `deferred: …` before `build_client()`. A run
  deferral, never ledger state (`decide()` stays pure; a deleted file cannot
  mint an unlocked day). `leetcode-guard.timer` gained 09:30 and 11:00 slots
  so a deferred run is re-decided at both boundaries. `--check` prints a
  `morning` line.

**A PC booted mid-morning** has a missing or yesterday's file until the
timer's `Persistent=true` catch-up lands, and that needs the network. Only
the enforce path, only inside 05:00–11:00, and only when the file is not
today's, both consumers retry for ≤ 180 s (5 s steps) and then proceed as
normal with a WARNING. Status paths never wait; tests pin the retry to 0.
The refresher itself retries an unreadable backend every 5 s for 150 s
(`REFRESH_RETRY_SECONDS`) before exiting 1 with a WARNING: a PC booted at
07:48 had no DNS for its first seconds, and the old single try left the next
chance at the 07:50 tick (2026-11-07). A sign-in that Firebase refuses (an old
password in `~/.config/crdt-sync/password`) is not retried: it exits 1 at once,
because each try counts towards the account's lock (2026-12-23).

`next_step` holds the name of the next step of a live session.
It holds `null` after the last step.
The phone and the PC share the names.
Both test them with `wake_alarm/tests/fixtures/session_legs.json`.

## The `i3` bar shows the dots

The bar shows one dot per step and the time the locks come back.
You see a line like `● ◉ ○ ○ ◷ 08:48`.
You did the steps with a full dot.
The dot in a ring marks the next step.
A box at the top right showed this until 2026-12-29.
But the box hid text and buttons.

- `wake-alarm-strip.service` runs `wake_alarm strip` (`session_strip.dart`).
- It checks the sign, the date, `outcome` and `exempt_until`.
- `status_bar.dart` writes the text to `$XDG_RUNTIME_DIR/wake-alarm-strip/bar`.
- Then it sends `RTMIN+13` to `i3blocks`.
- `testsAndMisc` keeps the block in `linux_configuration/i3blocks/morning_session.sh`.
- At the end of the session the job drops the file.
- Then the bar hides the block.
- If the job dies, `RuntimeDirectory=` drops the file.
- If no `i3blocks` runs, `notify-send` shows the dots.
- If `~/.config/i3blocks` lacks `morning_session.sh`, `notify-send` shows them too.
- `i3blocks` reads its list of blocks once, at the start.
- If you add the block, you must run `i3-msg restart`.

## Known limits (v1, deliberate)

- A lock already on screen is not lifted by a later publish: a session
  that completes at 09:45 after the 09:30 lock stays locked. The publish
  would have to arrive before the boundary. (The 05:00 login-arm no longer
  hits this: the day starts exempt.)
- A session finishing inside ~2 min before 09:30 may be seen as
  `in_progress` at the 09:30 tick and lock; bounded by the timer cadence.

## The workday stick (2026-09-23)

The carrot above only pulls on a day the PC is actually being used to enjoy
it — a weekend. On a workday the user leaves for the office regardless, so
losing/keeping the PC's lock was worth nothing, and powering the phone off
at ring time (which stops the alarm dead — nothing left to sync, no session
ever recorded) cost nothing either.

A miss on a Tuesday, Wednesday or Thursday costs him the next day too.
He pays this price for `failed`.
He pays it for `none` too, but not in the first 15 minutes.
A late `completed` costs him nothing.
`workday_penalty.dart` checks this at the end of each `session --refresh`.
It does nothing on a free day.
It signs and writes `~/.local/state/wake_alarm/workday_penalty.json`.
That file holds `penalty_date` (the next day) and `issued_date` (this day).
The file `morning_session.json` cannot hold this, as it tells only about this day.
`screen-locker` and `leetcode-guard` read both files the same way.

A phone-side stick (locking down distracting apps on the phone itself,
signalled to `phone-focus-mode`'s `focus-owner`) is the other half of this
and lives in `phone_app/`, not here — see its own commit/doc for the exact
signal shape.

## Commands

```sh
wake_alarm=~/.local/lib/wake_alarm/wake_alarm
$wake_alarm session --refresh   # it reads the phone and writes the file
$wake_alarm session --show      # it shows the file and what it means
$wake_alarm energy              # it shows how he felt
systemctl --user list-timers | grep wake-alarm-session
journalctl --user -u wake-alarm-session.service -n 20
leetcode-guard --check                    # the "morning" line
```
