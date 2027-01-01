import 'package:shared_preferences/shared_preferences.dart';
import 'package:wake_alarm_sync/services/alarm_ramp.dart';
import 'package:wake_alarm_sync/services/ramp_lost_days.dart';
import 'package:wake_alarm_sync/services/ramp_progress.dart';

/// The alarm schedule, which the user cannot weaken.
///
/// The alarm is deliberately **not** opt-in: there is no "set alarm" button to
/// forget and no cancel to reach for at 02:00. The time is baked in — the
/// earned ramp in `alarm_ramp.dart`, 08:00 down to 06:00 a minute per
/// dismissed non-workday morning — and the only edit the UI offers is
/// moving the *next* alarm **earlier**.
///
/// Earlier-only is what makes this tamper-resistant: every change the user can
/// make costs them sleep, so a half-asleep user has no lever that helps them
/// stay in bed. Moving it later, disabling it, or skipping a day are simply
/// not expressible.
class AlarmPolicy {
  /// Creates a policy for the next alarm's baseline and optional override.
  const AlarmPolicy({
    required this.baselineHour,
    required this.baselineMinute,
    this.overrideHour,
    this.overrideMinute,
    this.fireDate,
  });

  /// Resolves the next alarm after [now], given a [stored] one-shot override,
  /// the [earned] ramp dates (`RampProgress`) and the [lost] free and sick
  /// dates (`loadLostDays`).
  ///
  /// The ramp is evaluated for the day the alarm will actually **fire** on,
  /// not the day it is armed: `main()` and the home screen usually arm the
  /// evening before, and evaluating "today" there would arm tomorrow at
  /// today's (one minute later) time, every single day. Today is tried
  /// first; tomorrow always qualifies because the ramp never moves later.
  factory AlarmPolicy.resolve(
    DateTime now,
    int? stored, [
    Set<String> earned = const <String>{},
    String? consumedDate,
    String? overrideDate,
    Set<String> lost = const <String>{},
  ]) {
    final today = DateTime(now.year, now.month, now.day);
    var policy = AlarmPolicy._forDay(today, stored, earned, overrideDate, lost);
    // Built from fields, not today + Duration: on a DST day local midnight
    // plus N minutes is not N minutes past midnight on the wall clock.
    final at = DateTime(
      now.year,
      now.month,
      now.day,
      policy.hour,
      policy.minute,
    );
    if (!at.isAfter(now) || consumedDate == rampDateKey(today)) {
      policy = AlarmPolicy._forDay(
        DateTime(now.year, now.month, now.day + 1),
        stored,
        earned,
        overrideDate,
        lost,
      );
    }
    return policy;
  }

  factory AlarmPolicy._forDay(
    DateTime day,
    int? stored,
    Set<String> earned,
    String? overrideDate,
    Set<String> lost,
  ) {
    final base = rampMinutesOn(day, earned, lost);
    final key = rampDateKey(day);
    // A stored value at or after the baseline would be a weakening, so it is
    // ignored rather than trusted — the store is not a trust boundary. An
    // override dated before [day] was meant for a morning already gone (a
    // restored one whose alarm fired before the reinstall), so it lapses
    // rather than moving to the next day. Undated (pre-date) overrides keep
    // their old meaning: the next alarm, whichever day that is.
    final stale = overrideDate != null && overrideDate.compareTo(key) < 0;
    final override = stored != null && stored < base && !stale ? stored : null;
    return AlarmPolicy(
      baselineHour: base ~/ 60,
      baselineMinute: base % 60,
      overrideHour: override == null ? null : override ~/ 60,
      overrideMinute: override == null ? null : override % 60,
      fireDate: key,
    );
  }

  /// SharedPreferences key for a one-shot earlier override (minutes of day).
  static const String kOverrideKey = 'alarmPolicy.overrideMinutes';

  /// SharedPreferences key for the date (yyyy-MM-dd) consumed by an early fire.
  static const String kConsumedDateKey = 'alarmPolicy.consumedDate';

  /// SharedPreferences key for the date (yyyy-MM-dd) the override fires on.
  ///
  /// Synced with the override (`override_sync.dart`) so a reinstall can tell
  /// a still-pending early alarm from one that already rang.
  static const String kOverrideDateKey = 'alarmPolicy.overrideDate';

  /// SharedPreferences key for the ISO time the override was last set or
  /// cleared; the last-writer-wins stamp of its synced copy.
  static const String kOverrideEditedKey = 'alarmPolicy.overrideEditedAt';

  /// Hour of the ramp baseline on the day the next alarm fires.
  final int baselineHour;

  /// Minute of the ramp baseline on the day the next alarm fires.
  final int baselineMinute;

  /// Hour of the active override, or null when running at the baseline.
  final int? overrideHour;

  /// Minute of the active override, or null when running at the baseline.
  final int? overrideMinute;

  /// The `yyyy-MM-dd` day this alarm fires on, or null for a hand-built one.
  final String? fireDate;

  /// The hour the next alarm should fire at.
  int get hour => overrideHour ?? baselineHour;

  /// The minute the next alarm should fire at.
  int get minute => overrideMinute ?? baselineMinute;

  /// Whether an earlier-than-baseline override is currently in force.
  bool get isOverridden => overrideHour != null;

  /// Loads the policy for the next alarm after [now] (default: the clock).
  static Future<AlarmPolicy> load({DateTime? now}) async {
    final prefs = await SharedPreferences.getInstance();
    return AlarmPolicy.resolve(
      now ?? DateTime.now(),
      prefs.getInt(kOverrideKey),
      await RampProgress.load(),
      prefs.getString(kConsumedDateKey),
      prefs.getString(kOverrideDateKey),
      await loadLostDays(),
    );
  }

  /// Records a one-shot earlier alarm, returning false if it is not earlier.
  ///
  /// Rejecting a later time is the whole point: this is the only write the UI
  /// exposes, so it must be incapable of buying the user extra sleep. The bar
  /// is the next alarm as it stands — the ramp baseline, or an active
  /// override, which can only be moved earlier still.
  static Future<bool> setEarlier(int hour, int minute, {DateTime? now}) async {
    final minutes = hour * 60 + minute;
    final at = now ?? DateTime.now();
    final current = await load(now: at);
    if (minutes >= current.hour * 60 + current.minute) return false;
    final prefs = await SharedPreferences.getInstance();
    // The day it fires on is the day resolve picks *with* the new value: an
    // earlier time already past today moves to tomorrow.
    final fires = AlarmPolicy.resolve(
      at,
      minutes,
      await RampProgress.load(),
      prefs.getString(kConsumedDateKey),
      null,
      await loadLostDays(),
    );
    await prefs.setInt(kOverrideKey, minutes);
    await prefs.setString(kOverrideDateKey, fires.fireDate!);
    await prefs.setString(kOverrideEditedKey, _stamp(at));
    return true;
  }

  /// Dates and stamps an override set before overrides carried either.
  ///
  /// Without this an early alarm already pending when the app was updated
  /// would never sync, so a reinstall that night would lose it. Its day is the
  /// one it would fire on now; one that is not in force is left alone.
  static Future<void> stampOldOverride({DateTime? now}) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getInt(kOverrideKey) == null ||
        prefs.getString(kOverrideEditedKey) != null) {
      return;
    }
    final at = now ?? DateTime.now();
    final policy = await load(now: at);
    if (!policy.isOverridden) return;
    await prefs.setString(kOverrideDateKey, policy.fireDate!);
    await prefs.setString(kOverrideEditedKey, _stamp(at));
  }

  /// Clears the one-shot override, returning to the baseline.
  ///
  /// Called after the alarm fires. Without this the first early start would
  /// become permanent, and the user would have no way back to the ramp short
  /// of reinstalling — a one-way ratchet with no reset is a trap, not a
  /// defence.
  static Future<void> resetAfterFire({DateTime? now}) async {
    final prefs = await SharedPreferences.getInstance();
    final hadOverride = prefs.getInt(kOverrideKey) != null;
    await prefs.remove(kOverrideKey);
    await prefs.remove(kOverrideDateKey);
    if (hadOverride) {
      final at = now ?? DateTime.now();
      await prefs.setString(kConsumedDateKey, rampDateKey(at));
      // Stamped, so the clear syncs too: a reinstall must not bring back an
      // early alarm that already rang.
      await prefs.setString(kOverrideEditedKey, _stamp(at));
    }
  }

  static String _stamp(DateTime at) => at.toUtc().toIso8601String();
}
