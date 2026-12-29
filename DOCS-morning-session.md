# The morning session — what happens after the ring stops

The ring proved you stood up. It did not stop you lying back down: the
2026-09-16 observation was "I do the tags, the walk and the questions, and
then go back to sleep". So since that day **the dismiss does not end the
morning**. It hands over, inside the same `AlarmActivity`, to a silent
checklist that only ends when you are showered, dressed and sitting at the
desk — and the alarm comes back if a step is missed or the phone lies still.

Owner: `phone_app/lib/services/morning_session.dart` (the record),
`session_rules.dart` (what moves it), `screens/session_screen.dart` (the
driver), `session_handoff.dart` (how the ring reaches it).

## The legs

```
weigh in  ->  bathroom tag (≤ 2 min later)  ->  shower  ->  bathroom tag again
          ->  wardrobe tag  ->  desk tag  ->  done
```

| leg | passes when | window (re-ring at) | notes |
|---|---|---|---|
| `bathroomIn` | bathroom tag with a *pending* weight ≤ 2 min old | start + 10 min | the typed weight is not a leg; the tag is what proves you walked to the scale |
| `showerDone` | bathroom tag **≥ 8 min** after `bathroomIn` | `bathroomIn` + 18 min | its own window: 10 min composed with the 8-min floor would be a two-minute target, hit wet |
| `dressed` | wardrobe tag | previous + 10 min | |
| `atDesk` | desk tag | previous + 10 min | |

**A later tag catches up a forgotten one** (`LegPass.caughtUp`, 2026-11-01:
shower tag forgotten, re-rung while dressing). The weigh-in never catches
up, and the shower's 8-minute floor still applies.

When you end a leg, the app keeps it.
The app skips a leg that has no tag and no backup code (`LegPass.skipped`).
So you can use the app before you set up the tags.
With no tags at all, you just type your weight.
You get no session on a day with `RingSkip.away`.
On that day the ring screen first sends `dismissed` to the PC.
It waits 15 seconds at most, and then it shuts.
If it shuts too soon, it stops the push.
The PC missed `dismissed` that way until 2026-12-23.

**Weight and energy.** The weight is typed, 30–250 kg; more than 3 kg from
the last confirmed value must be typed twice (`weight_entry.dart`). The
energy is one of five chips, 1–5, and is required before the weight submits
(`session_checkin.dart`): not proof of anything, just the one number worth a
tap while standing at the scale. Without a bathroom tag the check-in passes
the first leg by itself — there is nothing to walk to.

## What rings, and how

- **A missed window** re-rings through an **AlarmManager alarm**
  (`SessionReRing.schedule`, request code 1003, `setAlarmClock` like
  the daily one). Not a Dart timer: the session screen can be killed, paused
  or rebooted away, and the deadline has to survive all three. `BootReceiver`
  restores it; `SessionReRing.restore` drops an instant that has already passed
  (see *Gotchas*).
- **No still-phone check.** An accelerometer watch (`MotionMonitor.kt`, 4 min
  without motion) existed for one day and was deleted on 2026-09-17: it only
  ran while the session screen was in front, and the real routine leaves the
  app on purpose (a podcast before the shower), so it was off for most of the
  session and never rang on the one morning it was watched. The deadlines are
  the only re-ring. Do not bring it back as a foreground service without a
  morning that shows a lie-in the ≤ 10-minute windows missed.
- When Dart rings a deadline itself it routes to `/ring` afterwards, in case
  the full-screen intent lands on the live `singleInstance` activity instead
  of recreating it.
- **Silencing a re-ring is the full dismiss sequence**: tag 1, the walk,
  tag 2, three questions. The ring screen's `_finishDismiss` sees a live
  session for today and resumes it with `reRings + 1`. `re_ring_reasons`
  says why: `deadline:<leg>`, or `bypass:<cause>` when a bypass restarted
  the ring (`DOCS-bypass.md`).
- **A silent buzz 3 min before each deadline** (`SessionWarn.kt`, request
  code 1004), armed and cleared only with the re-ring.
- **One re-ring per leg.** After a deadline re-ring is dismissed the leg is
  in `deadlineRung`; 5 min after its deadline (`bypassGrace`) it passes as
  `LegPass.bypassed` — the dead-tag hatch, paid for with one full ring.
- **You have three more ways to pass a dead tag.** You find them below.
- **Three re-rings per morning** (`maxReRings`). A window missed with none
  left ends the session as `failed`, silently. This is the agreed cap and the
  known weakness: three rings of misery buy silence.
- The Dart tick also rings a deadline the native alarm should have fired
  (20 s grace) — ringing twice is harmless, missing it is not.

Everything is **persisted after every change** (`session_store.dart`,
`session.current`) and driven by wall-clock instants, because a re-ring
replaces the whole Flutter engine and resumes from the store.

## You can pass a leg when its tag is dead

You tore the desk tag on 2026-12-29.
You can now pass a leg in four more ways.

- **You can walk 100 steps** (`walk_button.dart`).
  You need just the phone.
  You need no tag, no code, no NFC, no network and no PC.
  You tap the walk button on the leg.
  Then you take the phone on a walk.
  The button shows the count, and the leg ends at 100.
  Each leg needs a new walk.
  The ring wants 100 steps too when it skips the tags.
  You can cheat this: you can shake the phone.
  You type your weight before the first walk.
  The app keeps that weight while you walk.
  If you stop for 2 minutes, you must type it again.
  The app needs the right to count steps.
  If the phone counts no steps, the app skips the leg.
  Before that, you get one more ring and 5 more minutes.
- **You can scan a backup code** (`code_scan_button.dart`, `code_camera.dart`).
  You pick a thing that has a bar code or a QR code.
  You must keep the thing in its room.
  You save one code per room in the app, below the tag.
  Each leg then shows a camera button.
  The app takes the code as the tag.
  You need no NFC and no network.
  If you save a code, you must do its leg with NFC off too.
  You can cheat this: the app takes a shot of the code too.
- **You can swap the desk tag.** The desk leg shows a swap button.
  You tap the button, and then you tap a new tag.
  The app saves the new tag and ends the leg.
- **You can use the PC** (`scripts/phone_session_tap.sh`, `PcTap.kt`).
  `phone_session_tap.sh desk` ends the desk leg.
  `phone_session_tap.sh desk 043edfb3` makes that tag the desk tag.
  You can name each of the three rooms.
  The PC needs `adb` to reach the phone.
  Android drops the command if an app sends it.

`session_tag_input.dart` takes all four like a real tag.
So you still do the legs in turn.
The shower leg still takes 8 minutes or more.
The app keeps the codes in the tag list, after the three tags.

## Leaving the app, and coming back

The checklist lives in `AlarmActivity` (NFC reader mode and the kept-on
screen are asserted there), and the launcher starts `MainActivity`. Until
2026-09-17 a home gesture or a recents swipe therefore lost the screen for
good: the re-ring still fired, but the app opened on the home screen with no
way back to the leg. Now **every launch while the morning is live lands in
`AlarmActivity`**, and the home screen is unreachable until the session is
over:

- `MainActivity.resumeMorning()` runs in `onCreate` *and* `onResume` (the
  activity is `singleTop`; a warm instance never re-runs `onCreate`), before
  any Dart and before the permission prompt — a permission dialog must never
  come up over a ring. It starts `AlarmActivity` with the `route` extra and
  finishes itself.
- It decides natively, from `SessionNotice.kt`: a cache Dart rewrites on
  every leg change (`updateSessionNotice`, always paired with `armReRing` in
  `session_notice.dart`) holding the session's **date** and the leg label.
  A cache dated any other day is ignored, never resumed — the phone dying
  mid-morning must not open a dead checklist the next evening. Flutter's
  own preferences file is deliberately not parsed from Kotlin.
- **A sounding ring wins.** `AlarmService.running` routes the launch — and
  `AlarmActivity.getInitialRoute()` — to `/ring` whatever the extra says,
  so a swiped-away ring reopened from the launcher gets the dismiss
  sequence, not the home screen or a checklist over the noise.
- **An ongoing notification** ("Morning session — Tap the bathroom tag",
  counting down to the re-ring) is one tap back to the leg. Silent channel,
  `setOnlyAlertOnce`, native chronometer, so Dart posts it per leg, not per
  tick. `finishSession` is the only thing that cancels it. The launcher
  redirect is the guarantee; the notification is the convenience.
- `main_session_probe.dart` asks `morningLive` before its test ring, so a
  relaunch of the probe during a session resumes rather than rings.

## History and sync

Finished sessions go to `session.history` (30 kept). The home screen shows
the last seven (`home_history_card.dart`) with weight deltas. The record
rides on the synced `alarm.json` like the ring tags do
(`session_sync.dart`): `session_tag_ids`, `morning_sessions` (14),
`latest_weight_kg` (`{date, kg}`), `latest_energy` (`{date, level}`) and
`current_session` — the live session while one runs, `{}` once it is over.
The PC reads the two numbers with `python -m wake_alarm._weight` /
`_energy` (Firebase only, same device discovery as the alarm); diet-guard's
`sync` imports the weight lazily for its protein target. The PC alarm parser
ignores every field it does not name. Sessions merge per date, newest
`updatedAt` wins, so a reinstall gets its history back; `current_session` is
never applied from a peer — a live session in history would stop
`SessionHandoff.afterDismiss` starting the morning it belongs to.

**The session is published twice**: once when it starts (`SessionScreen._init`,
strictly after the session is saved and on screen — a publish racing the load
stages nothing, and the PC would then lock an honest morning) and once when
it finishes. That is what lets the PC tell "started, not finished" from
"never started" and defer the workout and LeetCode locks only while the
morning is actually being earned: **`DOCS-morning-session-pc.md`**.

## Gotchas — each one cost a real run

- **Route replacement runs the new screen's `initState` before the old
  screen's `dispose`.** The ring screen's dispose used to clear the NFC
  handler the session had just registered, so the session never heard a tag
  (Pixel, 2026-09-16). `AlarmScheduler.clearNfcListener` now clears only if
  *that instance* registered the handler. The emulator harness gives each
  screen its own instance for the same reason.
- **Android replays `BOOT_COMPLETED` to a force-stopped app on its next
  launch.** After `am force-stop` during a test, a plain launch delivered
  BOOT_COMPLETED (`WakeAlarmBoot` log), the restore re-armed a
  nine-minute-old deadline, and the phone rang in the evening with no session
  running. A stored instant in the past is now dropped, never fired.
- **`ValueKey<int>(syncEpoch)` twice in one `Column`** — the history card and
  the presence line — mis-reconciled silently in release and painted the old
  presence element in the card's slot. Keys in one child list must differ.
- **The step stage has no wait since 2026-12-24.**
  The old wait held the ring on for two minutes.
  Nothing you did could cut it.
  The app now wants 100 steps when it skips the tags.
- **`developer.log` is invisible in release logcat.** Session and challenge
  logs use `debugPrint` (`WakeAlarmSession:`, `WakeAlarmRing:`), which is
  what the emulator harness and a bad morning are debugged from.
- The volume ramp is ten minutes to full, not one.

## Testing it without a bathroom

`lib/main_session_probe.dart` runs the real app on `FileDrivenScheduler`
(`lib/probe/`), which replaces NFC and the step count with files under
`/sdcard/Android/data/com.kuhy.wake_alarm_sync/files/`.
`phone_app/scripts/emu_morning.py` drives it:

```sh
flutter run -d emulator-5554 --debug -t lib/main_session_probe.dart > run.log
scripts/emu_morning.py --log run.log dismiss    # ring1, 30 steps, ring2, answers
scripts/emu_morning.py energy 3                 # one of the five chips
scripts/emu_morning.py weight 72.4
scripts/emu_morning.py tag bath                 # then wait 8 min, tag bath again
scripts/emu_morning.py home; scripts/emu_morning.py launch   # back on the leg
scripts/emu_morning.py rering                   # the deadline broadcast, now
scripts/emu_morning.py --log run.log dismiss    # resumes at the same leg, 1/3
scripts/emu_morning.py tag ward; scripts/emu_morning.py tag desk
```

Verified this way on 2026-09-16 (API 36 AVD): the whole morning including a
re-ring and the resume; on 2026-09-17 the home-and-relaunch round trip on a
leg and during a ring. `flutter build apk --debug --target`
produced an APK that ran `main.dart` instead; `flutter run -t` did not.
The phone remains the only test of the AlarmManager deadline with the
screen off and the app swiped away.

**You can test the camera on a fake phone.** The probe saves `desk` as the desk code.
You show the fake phone a QR code of that word:

```sh
qrencode -o /tmp/qr.png -s 24 desk
emulator -avd pixel6a_api36 -read-only -camera-back virtualscene \
  -virtualscene-poster table=/tmp/qr.png
adb emu automation play $ANDROID_HOME/emulator/resources/macros/Walk_to_image_room
```

A clean-tree `flutter build apk --debug -t lib/main_session_probe.dart`
held a build slot for 62 s (board build, load ~18). Measured back to back
on 2026-11-22 at load ~12: 54.5 s at the old HEAD, 41.5 s and 35.7 s with
these three changes (59.4 s before them at load ~18):

- `org.gradle.caching=true` (`android/gradle.properties`): a fresh worktree
  pulls plugin, Kotlin and dex outputs from `~/.gradle/caches/build-cache-1`.
- `app/build.gradle.kts` runs `compileFlutterBuild<Variant>` (the ~20 s Dart
  kernel compile) before `pre<Variant>Build`. Gradle runs one task per
  project at a time without the configuration cache, which FlutterTask does
  not support; the compile used to start 8 s late and block Kotlin, dex and
  manifests behind it.
- Debug APKs drop `lib/armeabi-v7a`, `lib/x86` and the engine's Vulkan
  validation layer: debug installs only reach the arm64 Pixel and the
  x86_64 emulator. The APK shrinks from 182 MB to 134 MB, and merging and
  zipping it gets faster. Release keeps every ABI.

What stays fixed: ~20 s of Gradle start and configuration (`~/.gradle`
sets `daemon=false`, so every build pays a cold JVM) and the Dart compile
of a 106 MB `app.dill`.
