# The ring stands alone

Since 2026-12-25 no other app backs the alarm up.
Before that, the app also set an alarm in the Clock app.
So the ring has to survive a restart, a crash and a broken tone by itself.

## When a cut-off ring comes back

`LateRing.decide` holds the whole rule. It is a pure function, tested in `LateRingTest`.
Both limits are 15 minutes (`LateRing.LIMIT_MS`).

| Case | What happens |
|---|---|
| `SILENT`: a restart cut the ring off, and it last rang under 15 minutes ago | Vibration and the ring screen, no sound at all |
| `AGAIN`: the ring died with no restart (a crash, an update) | It rings again with sound |
| `MISSED`: the phone was off at the alarm time and is back within 15 minutes | It rings as usual, since it never rang |
| Back later than that | Nothing rings. The day still counts as a miss or a bypass |

kuhy chose this: back in minutes it rings by itself but silent, back hours later there is no point.
A time picked after it has passed that day is never `MISSED`: `armed_at` must be before it.
Free days, sick days and a dismissed day never ring.

## How it comes back

- `AlarmService` writes a sign of life every 15 seconds (`RingState.beat`).
- With each one it moves an exact alarm 60 seconds ahead (`RingResume.guard`, request code 1008).
  If the process dies, that alarm goes off and the ring comes back.
- Each arm path ends in `RingResume.arm`: boot, update, clock or time zone change, app start.
  It sets an alarm 5 seconds ahead when a ring is missing.
- If Android refuses the ring, `RingResume.retry` tries again every 30 seconds.
- Tomorrow's alarm is armed when today's fires, not at the dismiss.

Never start `AlarmService` straight from a boot broadcast.
Android refuses the `mediaPlayback` type there, and the app crashes.
The service asks for `systemExempted` first, which is allowed, and `mediaPlayback` second.

Android delays the notification of a `systemExempted` service by 10 seconds, and the ring screen with it.
`RingNotice` asks for `FOREGROUND_SERVICE_IMMEDIATE`, which removes that delay.

## Before the first unlock

After a restart at night the normal stores are locked, and reading one throws.
Android sends `LOCKED_BOOT_COMPLETED` then, and `BOOT_COMPLETED` only after the unlock.

- `RingState` keeps what the ring needs in storage that is open before the unlock.
  It copies the alarm time, the free and sick days, and today's dismiss.
- Code on the locked path must ask `DirectBoot.unlocked` before it reads any other store.
- Flutter cannot run yet, so `LockedRingActivity` shows the time and asks for the unlock.
  Then it opens `AlarmActivity`.
- `DailyRing.adopt` writes the missing records after the unlock.

## The sound

`RingSound` tries the alarm tone, then the ringtone, then the beep in the app (`res/raw/ring_fallback.wav`).
A tone that fails moves on to the next one. If all fail, it starts over in 3 seconds.
Each sign of life also checks that the sound is still playing.

`res/raw/keep.xml` keeps the beep in the release build. Without it the shrinker drops the file.
