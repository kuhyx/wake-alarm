# The wake-time ramp ("cooking the frog")

The alarm starts at 08:00 and moves one **earned** minute earlier at a time,
down to a permanent 06:00. Owned entirely by the phone
(`phone_app/lib/services/alarm_ramp.dart`, `ramp_progress.dart`).

The floor was 07:00 until 2026-12-13. Now the ramp keeps going past 07:00 to
06:00, with the same rule. The earned minutes keep counting, so the ring time
does not jump.

## The rule

- A **Monday, Friday, Saturday or Sunday** whose alarm rang and was dismissed
  that same day earns one minute (`RampProgress.recordDismiss`, called from the
  ring screen's dismiss before it re-arms).
- **Tuesday–Thursday** (`freedays.WORKDAYS`) earn nothing and ring at the time
  of the most recent non-workday: a minute earned on Monday first shows on
  Friday.
- A missed alarm earns no minute, and the ramp drops that minute.
- A free day or a sick day moves its minute to a Tuesday.
- The code in `rampMinutesOn` does the sum for each day.

## A Tuesday pays back a lost minute

The code in `isMakeupDay` holds these rules. It pays no debt before `2027-01-01`.

- Each free or sick day on the ramp owes one minute.
- A sick day that keeps the alarm owes no minute.
- The next Tuesday pays one minute back.
- That alarm wakes you one minute early.
- You earn the minute when you stop that alarm.
- Each Tuesday pays one minute, so three lost days take three weeks.
- A Wednesday pays a minute when the debt needs more than the Tuesdays left.
- A Thursday pays a minute when the Wednesdays run out.
- The count of days left stops at the day the ramp should hit `06:00`.
- If you miss that Tuesday, the next Tuesday takes the debt.
- The debt counts lost days since `2026-09-28`.
- The code finds the debt each time and keeps no list.
- The code reads the earned dates, the free days, and the sick days.
- A Tuesday that pays still keeps the stick rules.
- The graph shows a dot on each Tuesday that paid.

## What changes at 07:00

The first alarm set for 07:00 or earlier moves bedtime limits earlier:

- PC: the trigger calls `wake_alarm/_seven_latch.py`. That runs the root
  helper `scripts/pc/seven_latch.sh`, which writes tomorrow's date to
  `/etc/wake-alarm/seven_from` once and never changes it. From that date,
  `earned_time` puts the PC shutdown ceiling at 22:00 instead of 22:30.
- Phone: each time the alarm is set for 07:00 or earlier,
  `SevenSignal.kt` sends focus-owner `SEVEN_REACHED` with the ring date.
  focus-owner keeps the earliest date. From that date the night curfew starts
  at 22:00 instead of 22:30.

An earlier one-shot alarm at 07:00 or before also counts. Both sides only
look at the ring time.

## Why a set of dates, not a counter

The earned dates are a grow-only set: each date counts once, so a re-run, a
duplicate sync or a double dismiss cannot move the alarm twice, and nothing can
run it away. It rides the synced `alarm.json` record (`settings_sync.dart`,
field `ramp_earned_dates`) as a union, so a reinstall gets every minute back.
`rampSeedDates` holds the three mornings earned before dates were recorded
(2026-09-25/26/27).

## Where it is *not*

The PC no longer computes a ramp: it trusts the time the phone publishes,
clamped to ≤ 08:00, and falls back to 08:00. The Kotlin side has no ramp
either: the alarm only moves when a Dart dismiss earns a minute and re-arms, so
the native re-arm after a free day, a missed ring, a boot or the watchdog is
already the right time by re-using the stored one.

`workdays` in `alarm_ramp.dart` and `STICK_DAYS` in `WorkdayStick.kt` are
literal copies of `freedays.WORKDAYS`;
`wake_alarm/tests/test_workday_mirrors.py` fails when either drifts.

## Graph

The home screen has a graph tile. It opens `ramp_graph_screen.dart`, which
plots the ring time for each calendar day as a step line from 2026-09-25
(07:59) to today. The maths is in `ramp_graph_service.dart` and has unit tests.

- **History** is computed from the earned set with `rampMinutesOn`. It is not
  read from any log, so it has no gaps. Nothing before 2026-09-25 is shown.
- **Markers**: a filled dot is an earned day, a hollow ring is a free day, a
  triangle is a sick day and an × is a missed day. Tuesday to Thursday are a
  plain workday hold with no marker. A one-line legend sits under the chart.
- **Missed rule**: a past day is missed when it is a Monday, Friday, Saturday
  or Sunday, is not a free day or a sick day, is on or after 2026-09-28 (the
  first day after the seeds), and is not in the earned set. A day the phone
  was off also looks missed.
- **Forecast** (dashed): the hit rate is earned days divided by eligible days
  (Mon/Fri/Sat/Sun, not free, not sick) over the last 28 days. "Days of data"
  is calendar days since 2026-09-25, capped at 28. Under 14 days, the ideal
  rate of 1.0 is used, which is 4/7 of a minute a day. The forecast walks day
  by day: a future free or sick day earns 0, and each other eligible day adds
  the hit rate to a running sum. Each time the sum passes a whole minute,
  that day becomes a made-up earned date, and the ring time is read with the
  real `rampMinutesOn`. So the lag and the 06:00 floor match the real alarm.
  Free and sick days you mark later move the forecast the next time the
  screen opens.
- **Caption**: the first date that rings at 06:00 "if you keep this pace",
  the calendar days left, and which rate is in use ("observed" or "ideal").
  When the observed rate is 0, the caption says "no projection" and no
  dashed line is drawn.
- **Expand** switches the x-axis between a 30-day forecast and the full
  forecast to the 06:00 date.
- **Show dismiss times** is a chip that is off on every visit. When on, it
  plots the dismiss time of the mornings that exist (up to the last 30; never
  backfilled) and widens the y-axis to fit them, up to 2 h past the ring time.
- Tap or hover the chart to see the date and ring time of the nearest day.
  There is no zoom or pan.

The computed series was checked once against the PC's incident logs; those
logs are not read by the app.

### On the PC

The same `main.dart` runs on Linux, Windows and macOS. At startup it picks a
platform layer (`platform_layer.dart`). Android gets the real alarm. Desktop
gets an `AlarmScheduler` that sends nothing and has no ring, session or
enforcement route; it opens the graph. A widget test fails if the desktop app
makes a MethodChannel call or can reach an alarm route.

The desktop only reads. It signs in to Firebase through `crdt_sync_flutter`'s
loopback flow with the registered Desktop client, then pulls
`ramp_earned_dates`, the session history and the free-day and sick-day pools
(`desktop_pull.dart`). Every remote is wrapped in `ReadOnlyStore`, which drops
writes. The first time, it asks for the sync passphrase and keeps it in the
system keyring (`flutter_secure_storage`, libsecret on Linux). Until then the
graph says "Locked: enter passphrase". When the pull fails it says "Not synced
yet" with a Retry button. The free-day and sick-day screens are read-only
lists; mark days on the phone or with the PC CLIs.

The Desktop client id and secret are never committed. A build without them
says "Desktop sign-in not configured".

Run it with:

```bash
scripts/run-ramp-graph.sh            # builds the Linux bundle if missing, then runs it
scripts/run-ramp-graph.sh --rebuild  # build again first
```

The script reads the client from `~/.config/crdt-sync/desktop_client.json`.
The night run (`scripts/nightly.sh`) builds the Linux app.
Nothing builds the Windows or Mac app now.
We ship no desktop files.
We ran the Linux app on this PC.
We never ran the Windows app.
We never ran the Mac app.
