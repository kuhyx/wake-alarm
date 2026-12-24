# A reinstall keeps your tags, your home, and your alarm time

This page shows how the phone app keeps your data safe.

## The sync log holds the tags and the home

A reinstall on 2026-09-11 lost both tags and the home.
The app had kept them just in `SharedPreferences`.
But your flat owns them, not one install.
So `lib/services/settings_sync.dart` puts them in the `alarm.json` record.
It adds two fields there, `nfc_tag_ids` and `home_location`.
The PC reads that same record.
It reads just the hour and minute fields, and it skips the rest.

`AlarmSyncService.pushWith` runs a full `syncLog` tick.
The tick pulls each device folder.
It merges each field by its HLC stamp.
Then it pushes the log.

`AlarmPublisher.publish` wraps that tick.
It stages your local edits first.
It runs the tick next.
Then it writes the new values back to `prefs`.
That last step brings your data back.
A test on 2026-09-11 used a fresh `wake_alarm_api36` install.
The app got both tags and the home back with no taps.
It took just the Google sign-in.

- **The last edit beats the rest, by wall time.**
  `roomProof.editedAt` and `homeLocation.editedAt` hold the time of each edit.
  A value from the log keeps the wall time of the log.
  The app tests wall time and skips the rest of the HLC stamp.
  A test of the rest would push the same value back on each tick.
- **An old value may lack a stamp.**
  The app stages it at `epoch + 1 ms`.
  The app pushes it when it knows no other value.
  Each real edit beats it.
- **The app pushes a new tag when you leave the `Settings` screen.**
  The app then calls `_syncToPc()`, not just `_loadSyncState()`.
  Without that call, the tag would miss the PC until a cold start.
- **`setLocal` merges your edit into the record.**
  A write of the whole record would drop these fields from each push.
- **`HomeBody.syncEpoch` builds the home line again after each sync.**
  So the screen shows your home at once.
- **The sync treats the `AVD` as a real device.**
  Its folder beats the phone by HLC as long as you keep it.
  You must drop `wake-alarm-sync/devices-e2e/<emulator-uuid>` once your test ends.

## A reinstall does not push the default time (2026-12-07)

A fresh install has no ramp until its first pull.
So it would store the default time, near 08:00.
Its fresh HLC stamp then beat your real time.
Then the PC used the wrong time.

`AlarmSyncService` now keeps a flag, `alarmSync.firstPullDone`.
The flag lives in `prefs`, so a reinstall wipes it.
`open()` gives the flag its first value.
If you install on top of the old app, its log has alarm fields.
So `open()` counts that install as pulled.
It does not count a reinstall as pulled.
You must keep that choice in `open()`.
The session code and the lock code push the log too.
They would bring the old alarm fields in first.

Without the flag, `AlarmPublisher` sets the phone alarm but stores **no** alarm fields.
It skips the Clock app, since a bad pull would leave that alarm on.
If it has a server, it takes these steps.

1. It stages and pushes the log without the alarm fields.
2. The merge brings the old time back with its own HLC stamp.
3. So the PC keeps that time.
4. The app takes the old ramp and the old early alarm.
5. It sets the flag and works out the time again.
6. Then it stores that time, sets the alarm, and pushes the log.

A lost network, a server error, or no password can stop the pull.
The app then shows `Waiting for first sync — <reason>`.
The next `publish` tries the pull again.
If it has no server, the app stores no time.
So it can't take the default for a pulled time later.
Just the alarm code sets the flag.
`publish` gives back the time that it set.
`HomeScreen._syncToPc` runs `_applyPolicy()` again when the two times do not match.
So the app shifts the alarm and the big time in one go.

## The log holds the early alarm too

`override_sync.dart` puts it in the field `early_override`.
The field holds `{minutes, fire_date}`, and a clear sets both to `null`.
`alarmPolicy.overrideEditedAt` holds its stamp.
`setEarlier` notes the day of the ring in `alarmPolicy.overrideDate`.
`resetAfterFire` stamps the clear.

The app takes an early alarm from the log if all this is true.

- The copy in the log has a later stamp than the phone.
- The alarm still has its day to come, or it rings on this day.
- `consumedDate` does not hold that date.
- The alarm beats the ramp time on that day.

The app drops an early alarm once its day ends.

The old app kept no day and no stamp for that time.
`AlarmPolicy.stampOldOverride` adds the day and the stamp.
