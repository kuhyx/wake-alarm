# Task: Verify & Deploy `wake-alarm` Early-Override & False-Lockdown Fix on Pixel 6a

## Context
The user used **"Wake me up earlier"** (`05:45`), woke up, and completed the full morning dismiss + session sequence (`tag 1 -> 25 steps + 2 min -> tag 2 -> 3 challenges`). Because `AlarmPolicy.resetAfterFire()` cleared `kOverrideKey` at `05:45`, `AlarmPolicy.resolve()` immediately saw today's baseline alarm (`07:31`) as still in the future and re-armed a **second** alarm on the same morning—which then triggered a false bypass/lockdown (`LOCKDOWN_UNTIL_EOD`) even though both morning routines were completed.

Commit `edd2bcb` added:
1. `AlarmPolicy.kConsumedDateKey` in `phone_app/lib/services/alarm_policy.dart` so `resetAfterFire()` marks today consumed when an early override fires, advancing `AlarmPolicy.resolve()` to tomorrow.
2. A duplicate-daily-ring guard in `AlarmReceiver.kt` (`RingWatch.dismissedOn(context, LocalDate.now())`) to skip re-ringing on an already-dismissed day.

## Verification & Fix Instructions
1. **Audit edge cases in `wake-alarm` (`phone_app`):**
   - Check `RingScreen._finishDismiss()` (`phone_app/lib/screens/ring_screen.dart`), `StickAlarm.kt`, `PoolSyncAlarm.kt`, `Bypass.kt`, and `StickCheck.kt`:
     - Verify whether `StickAlarm` (scheduled at `baseline + 15 min` when `AlarmScheduler.schedule` ran) or `Bypass.checkRingKilled` / `Bypass.checkOnLaunch` can still fire a false `RING_KILLED` or `MISS` when:
       - An early override (`05:45`) is set the night before (`AlarmScheduler.schedule(5, 45)` arms `StickAlarm` for `06:00`), then after dismiss `AlarmScheduler.schedule(7, 30)` re-arms `StickAlarm` for tomorrow `07:45`.
       - The user opens the app or reboots mid-session (`SessionNotice.isLiveToday(context)` vs `RingWatch.dismissedOn(context, today)`).
       - `setEarlier` is called *after* a consumed morning (for tomorrow morning) — confirm `kConsumedDateKey` only skips `today` and still allows setting an early override for `tomorrow`!
2. **Run full test suites & static analysis:**
   - `cd phone_app && flutter analyze && flutter test`
   - Run Kotlin unit tests (`cd phone_app/android && ./gradlew testDebugUnitTest`).
   - Run Python tests (`pytest wake_alarm/tests/ --cov=wake_alarm --cov-branch --cov-fail-under=100`).
3. **Build, deploy & verify on Pixel 6a (`23181JEGR08034`):**
   - Build signed release APK with the canonical `kuhy` release key (`SHA-256: 9dcc2e6c053c44bb0507903b9dd351015ea7d4315b6ee6c853dd8d807b98f846`) and install via `adb install -r` (NEVER `uninstall` or `pm clear`).
   - Inspect on-device `EventLog` / `StickStore` / `RingWatch` prefs (via `run-as` if debuggable or `EventLog` dump / UI stakes & history screen) to confirm:
     1. What exact event caused the `2026-12-01` lockdown on the device (`stick_check` / `bypass` / `lockdown_sent` entry in `EventLog`).
     2. If the real on-device `EventLog` shows a different trigger (e.g., `Bypass` on `SUSPENDED` / `FSI_REVOKED` / `RING_KILLED` during session handoff), fix that exact path too!
     3. Verify setting an early alarm for tomorrow resolves cleanly without double-ringing or triggering a false lockdown.
   - Commit and push any additional fixes to `main`.
