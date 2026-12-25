# The phone half — how it rings, and what breaks it

Split out of `AGENTS.md` to keep that file under the repo's 250-line
gate. Read this before changing anything under `phone_app/android/` or
the ring/dismiss path in `phone_app/lib/`.

## Hand-written Kotlin, one MethodChannel

`phone_app/` is no longer just a time picker. It arms and rings its own alarm
(items 1/4) through Kotlin files behind **one** MethodChannel
(`AlarmChannel.kt`) on `MainActivity`/`AlarmActivity`:

`AlarmScheduler` (arm/cancel/re-arm) · `AlarmReceiver` (fires) ·
`AlarmService` (foreground service: wakelock, sound, vibration, full-screen
intent) · `AlarmActivity` (dismiss screen over the lockscreen) ·
`BootReceiver` (re-arm after reboot) · `DailyRing` (ring or skip) · `StepCounter` (item 3 fallback).
Free/sick days and the pre-alarm pool sync: `DOCS-sick-days.md`.
Restarts, crashes and the sound's fallbacks: `DOCS-ring-restart.md`.

**Never replace any of this with a pub plugin.** The stack is AGP 9.0.1 /
Gradle 9.1 / Kotlin 2.3.20; a plugin that will not compile against AGP 9 breaks
the build outright rather than degrading, and this is the one path that must
not break. Third-party plugins are acceptable only for droppable extras —
never for the ring path, and never for NFC or the step counter, both of which
the dismiss sequence now hard-depends on.

Things that are a hard crash or a silent no-ring, not a warning:

- **`STREAM_ALARM` is load-bearing — but it does not beat *every* DND mode.**
  `AlarmService` sets `AudioAttributes.USAGE_ALARM`; never
  `USAGE_MEDIA`/`STREAM_MUSIC`, which would be muted exactly when the alarm
  matters most. Measured on the Pixel 6a (2026-08-27), the muted-stream mask
  from `dumpsys audio` differs by zen mode:

  | DND mode | `zen_mode` | `STREAM_ALARM` |
  |---|---|---|
  | priority (`ZEN_MODE_IMPORTANT_INTERRUPTIONS`) | 1 | **not muted** (mask `0x1a6`) |
  | total silence (`ZEN_MODE_NO_INTERRUPTIONS`) | 2 | **MUTED** (mask `0x9be`) |

  The confirmed ring was under **priority DND** (`zen_mode=1`): player
  `state:started`, `usage=USAGE_ALARM` → `STREAM_ALARM(4)`, `mutedState:none`.
  **Total silence mutes the alarm stream system-wide**, and no audio flag
  escapes it — so "ignores DND" means priority DND, not total silence. If that
  gap ever matters, the fix is a zen-policy check at arm time, not an audio
  change. `raiseAlarmVolume()` does run on this hardware (observed raising
  `oldIndex:0` → 7, no `SecurityException`), which recovers a stream turned
  down to zero but not one muted by total silence.
- **The app starts the ring soft, but it sets the stream to max.**
  You need both, or the phone can lose its sound.
  `raiseAlarmVolume()` lifts the stream of the phone, since a stream at 0 makes no sound.
  `startRamp()` lifts the gain of the `MediaPlayer`.
  `RAMP_START_GAIN` (0.04) sets the first gain.
  The ring hits full gain at `RAMP_DURATION_MS` (10 min).
  The app squares the climb, since the ear hears gain that way.
  The notes in `AlarmVolume.kt` hold the test data.
  Each step reads `player` again, and `stopSound()` clears the queue first.
  So a late step can't touch a dead `MediaPlayer`.
- **When you leave home, your steps drop the ring.**
  The app calls `noteActivity` on each new step.
  It calls it on each touch of the text box too.
  The ring then holds `RAMP_START_GAIN` for 15 seconds.
  Then `AlarmVolume.gainAt` brings the gain back in 30 seconds.
  The climb still runs, so one shake can't buy ten soft minutes.
- **`foregroundServiceType="mediaPlayback|systemExempted"` must be on the
  `<service>` in the manifest AND one of them passed to `startForeground()`.** Omitting either is a
  hard crash the moment the alarm fires on API 34+ — and it is invisible on an
  API 33 device, which is why the API 36 AVD exists.
- **`setAlarmClock()`, not `setExactAndAllowWhileIdle()`.** It is Doze-exempt,
  needs no `SCHEDULE_EXACT_ALARM` prompt (`USE_EXACT_ALARM` covers an
  alarm-clock app), and it is what grants the receiver its foreground-service
  exemption when it fires with the screen off.
- **`FLAG_IMMUTABLE` on every `PendingIntent`** — mandatory since API 31; a
  mutable one throws at arm time.
- **`canUseFullScreenIntent()` gates, it does not warn.** From API 34 the grant
  can be revoked; `_armOwnAlarm()` in `home_screen.dart` refuses to report
  success and tells the user to grant it, because without it the alarm posts a
  notification the sleeping user never sees.
- **`min/target/compileSdk` are pinned explicitly** (28/36/36) in
  `android/app/build.gradle.kts`. They used to be delegated to the Flutter
  Gradle plugin, so there was no floor to reason about. minSdk 28 is what makes
  `android:showWhenLocked`/`turnScreenOn` plain manifest attributes.

**The picker is not enough to keep the alarm armed.** `LogStore` has **no change
stream** (the plan claimed one; it does not exist in `crdt_sync_dart`), so the
alarm is armed again by `main()`'s startup `rearm()`, both boot broadcasts, an
update, a clock change, every ring and the dismiss handler. Drop the ring's or
the boot's and the alarm rings once and then silently stops.

**The phone rings daily**, matching the PC's `ALARM_DAYS` (all seven days).
The two are deliberately not synced — a shared day set is item 8's shape, and
diverging defaults would have the halves firing on different days.

`lib/services/challenge.dart` owns the four challenge kinds. **Every kind
must keep its prompt on screen until it is answered.** A memorise-then-hide
kind existed once and was deleted outright: the ring screen is reached by
walking in from another room, so anything already gone by the time the user
looks at it is unsolvable, not merely hard.

Room proof is now a **strict, latched sequence**, owned by
`lib/services/dismiss_gate.dart`:

```
tag 1  ->  25 steps  ->  tag 2  ->  3 challenges
```

Every stage is required, they must happen **in that order**, and a stage once
passed **never reverts** — an unknown or out-of-order tag is ignored rather
than clearing progress. `room_proof.dart` answers only "did this one check
pass just now"; the ordering lives in the gate. Two *distinct* tags are
required: the same id in both slots is refused at registration, because one
tag satisfying both stages removes the walk that is the entire point.

The app wants 25 steps when you use the tags.
It wants 100 steps (`requiredStepsNoTags`) when it skips the tags.
Then just the step count proves your walk.
The app sets no wait.
The old wait let you shake the phone and then lie down.
It gave you no way to stop the noise.

**The bypass is the only fallback, and it is deliberately narrow.** After
`DismissGate.bypassAfter` (5 minutes) of ringing, or immediately when NFC is
off or fewer than two distinct tags are registered, the two *tag* stages are
skipped and the challenge count rises to 6. **The walk is never skipped** —
jumping straight to the challenges would let someone lie in bed for five
minutes and answer questions without standing up, which is weaker than the
gate this replaced. Without some such hatch a dead tag at 06:00 leaves an
alarm that literally cannot be switched off.

## Home presence — the alarm knows where it is

Away from home the tags are out of reach. `HomePresence.read` (Kotlin) reports,
`home_presence.dart` decides; away skips the two *tag* stages and **keeps the walk
and 3 challenges**. A *measured* away (other Wi-Fi, a fix outside the radius) is also
pushed as `away`, and the PC then stays quiet; an unreadable one is not, or location
off at home would silence it.

A strange network does not say how far home is.
The ring screen then finds its place and sends `away` once more.
The PC needs that for the workout lock.

- **Never "modernise" `WifiManager.getConnectionInfo()`.** It is deprecated at
  API 31 in favour of `NetworkCapabilities.getTransportInfo()`, and that
  replacement does not work here: the *synchronous*
  `ConnectivityManager.getNetworkCapabilities()` redacts every
  location-sensitive field, so `transportInfo` is null and the BSSID silently
  vanishes. Measured on the Pixel 6a (API 36, 2026-08-31) — connected to a
  known AP, fine location granted, location services on — the capabilities
  route returned `ssid=null bssid=null` while the GPS fallback quietly covered
  for it. Un-redacted `transportInfo` needs a `registerNetworkCallback`.
- **A redacted BSSID is `02:00:00:00:00:00`, not null and not an error.**
  Android returns it when fine location is missing *or* location services are
  off. Untreated it never matches: every morning silently reads "away".
- **Unreadable means away** — the user's explicit choice. A revoked permission
  therefore weakens the alarm rather than breaking it loudly, which is why
  `HomePresenceLine` puts the verdict *and its cause* on the home screen.
  **Unconfigured is not unreadable:** an install that never captured a home
  keeps the strict sequence, or shipping this would have deleted the gate.
- **Presence resolves before the missing-tags bypass** (`ring_startup.dart`).
  Both skips latch one-way, so whichever fires first fixes the count; the
  other order would give every away morning with NFC off the punitive 6.
  Equally, `activateBypass()` is refused after `activateAwayProfile()` — the
  ring screen's 5-minute timer fires unconditionally, and away mornings
  often cross it.
- **Registration passes `withFix: true`; the ring screen does not.** A Wi-Fi
  answer short-circuits GPS, which is what makes the verdict instant at home —
  but it also meant capture never recorded a coordinate, so the GPS fallback
  could only ever be configured with Wi-Fi off, i.e. never.
- **BSSIDs are a list, and the SSID matches too.** A dual-band router answers
  to a different BSSID per band and the phone roams overnight; one stored
  address would call a band switch "travelling".
- The read runs from `AlarmActivity` (foregrounded, so while-in-use location
  suffices). **Do not move it into `AlarmService`** — that would mean
  the `location` type plus
  `FOREGROUND_SERVICE_LOCATION`, on the one path that must not break.

**`ringNow` + `lib/main_ring_probe.dart` are a deliberate manual test
handle**, the phone-side equivalent of `wake-alarm.service` on the PC: the
normal arm path needs a sync backend connected, so there is no other way to
fire the ring on an emulator. The probe runs the **real** app widget and
pushes `/ring` — an earlier version rendered its own UI and so proved nothing
about the route. `flutter build apk` uses `lib/main.dart`, so the probe is
never the shipped entrypoint; `ringNow` is reachable only over this app's own
channel and arms nothing. Do not "clean these up" without replacing the
capability.

Emulator: `wake_alarm_api36` (Pixel 6a profile, API 36). The SDK tools are at
`~/sdk/Android/Sdk` but **not on PATH** — export `ANDROID_HOME` and add
`cmdline-tools/latest/bin`, `emulator` and `platform-tools` yourself. The
phone (Pixel 6a, `23181JEGR08034`) holds a **release-signed** build, so
`phone_deploy.sh` needs `--release` or the install fails with
`INSTALL_FAILED_UPDATE_INCOMPATIBLE`.

**Never pass `--build-number` by hand**, including for the probes: use
`phone_deploy.sh <app> --release --target lib/main_ring_probe.dart` and let it
pick. Android compares versionCode only upward, so a hand-picked number puts
the phone above what CI will mint and locks CI out until the commit count
catches up — the only other escape is an uninstall, which wipes the sync
identity (the tags and home come back from sync since 2026-09-11, see
below). This happened on 2026-08-31 (probe
builds at 200/201 stranded the phone at 207 against a ceiling of 156).
`.versioncode-offset` at the repo root is the recovery valve, read by **both**
`release-apk.yml` and the local gate so the two can only move together; it is
currently 101. `hooks/build_number_guard_pretool.sh` now blocks the bypass.

**The ring screen must close itself on dismiss.** `AlarmActivity` handles
`closeRingScreen` (the shared `AlarmChannel` holds `applicationContext` and
cannot finish an activity). Without it the dismiss screen stays up over the
lockscreen forever — back is disabled by design in both halves — and the live
instance would carry a satisfied room proof and the solved answer into the
next ring.

## The home screen's startup order, and the ring's clock

Moved here from `CLAUDE.md` on 2026-09-16 for its line cap; nothing below
has changed.

**`HomeScreen.initState` must stay strictly sequential.** It runs
`_applyPolicy()` → `_loadSyncState()` → `_syncToPc()` through one
`_bootstrapSync()`, because the last reads what the first two write and
`AlarmPublisher.publish` takes the service as a *parameter* — captured by
value, so a later assignment can never reach it. Running them concurrently
(as they once were) meant the startup publish always passed `null`, and since
that was the only publish site, **nothing published for three weeks** while
the PC honoured a record from 2026-08-09. `_pickEarlier` must publish too, or
the one schedule edit the app offers never reaches the PC.

Relatedly: `publish()` reports a missing *backend* and a missing *store*
differently on purpose. One string for both is what made the above look like a
configuration the user had never done, while Firebase was connected the whole
time.
