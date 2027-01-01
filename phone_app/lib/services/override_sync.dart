/// The one-shot early alarm (`AlarmPolicy.setEarlier`), on the synced record.
///
/// Before this the override lived only in SharedPreferences, so an uninstall
/// between moving tomorrow's alarm earlier and it ringing silently put the
/// alarm back on the ramp. It rides the alarm record as `early_override` =
/// `{minutes, fire_date}`; a cleared override (it rang, `resetAfterFire`) is
/// the all-null shape, so the clear propagates too -- the same pattern as
/// `home_location`. Last-writer-wins by the local `overrideEditedAt` stamp.
///
/// A restored override can only ever cost sleep, never buy it: it is taken
/// only while still pending (fire date today or later, not the day an early
/// alarm already fired on) and only when earlier than the ramp baseline on
/// that day, with the earned dates already merged.
library;

import 'package:shared_preferences/shared_preferences.dart';
import 'package:wake_alarm_sync/services/alarm_policy.dart';
import 'package:wake_alarm_sync/services/alarm_ramp.dart';
import 'package:wake_alarm_sync/services/alarm_sync_service.dart';
import 'package:wake_alarm_sync/services/ramp_lost_days.dart';
import 'package:wake_alarm_sync/services/ramp_progress.dart';
import 'package:wake_alarm_sync/services/settings_sync.dart';

/// Field holding `{minutes, fire_date}` of the one-shot early alarm.
const earlyOverrideField = 'early_override';

/// Stages the local override (or its clear) when its stamp beats the log's.
///
/// An install that never set or cleared one has no stamp and contributes
/// nothing, so a fresh install cannot clobber a pending override with blanks.
/// One set before overrides had stamps is dated and stamped here first; [now]
/// is injectable for tests.
Future<void> stageOverride(AlarmSyncService service, {DateTime? now}) async {
  await AlarmPolicy.stampOldOverride(now: now);
  final prefs = await SharedPreferences.getInstance();
  await stageField(
    service,
    earlyOverrideField,
    prefs.getString(AlarmPolicy.kOverrideEditedKey) ?? '',
    <String, Object?>{
      'minutes': prefs.getInt(AlarmPolicy.kOverrideKey),
      'fire_date': prefs.getString(AlarmPolicy.kOverrideDateKey),
    },
    configured: false,
  );
}

/// Takes the log's override into prefs when it is newer and still valid.
///
/// Run after the earned dates are merged, so the baseline it is checked
/// against is the restored ramp, not a fresh install's default. [now] is
/// injectable for tests.
Future<void> applySyncedOverride(
  AlarmSyncService service, {
  DateTime? now,
}) async {
  final field = service.field(earlyOverrideField);
  if (field == null) return;
  final prefs = await SharedPreferences.getInstance();
  final localStamp = prefs.getString(AlarmPolicy.kOverrideEditedKey) ?? '';
  if (!isNewer(field.$2, localStamp)) return;
  final value = field.$1;
  if (value is! Map) return;
  final minutes = value['minutes'];
  final fireDate = value['fire_date'];
  if (minutes == null) {
    // A newer clear: the early alarm rang (or was spent) on another install.
    await prefs.remove(AlarmPolicy.kOverrideKey);
    await prefs.remove(AlarmPolicy.kOverrideDateKey);
    await prefs.setString(AlarmPolicy.kOverrideEditedKey, stampOf(field.$2));
    return;
  }
  if (minutes is! int || fireDate is! String) return;
  final day = DateTime.tryParse(fireDate);
  if (day == null || rampDateKey(day) != fireDate) return;
  final today = rampDateKey(now ?? DateTime.now());
  if (fireDate.compareTo(today) < 0) return;
  if (fireDate == prefs.getString(AlarmPolicy.kConsumedDateKey)) return;
  final earned = await RampProgress.load();
  if (minutes >= rampMinutesOn(day, earned, await loadLostDays())) return;
  await prefs.setInt(AlarmPolicy.kOverrideKey, minutes);
  await prefs.setString(AlarmPolicy.kOverrideDateKey, fireDate);
  await prefs.setString(AlarmPolicy.kOverrideEditedKey, stampOf(field.$2));
}
