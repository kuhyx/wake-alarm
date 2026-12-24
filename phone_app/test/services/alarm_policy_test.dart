import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wake_alarm_sync/services/alarm_policy.dart';
import 'package:wake_alarm_sync/services/alarm_ramp.dart';
import 'package:wake_alarm_sync/services/ramp_progress.dart';

/// Every test pins "now": the baseline is the ramp, so an unpinned test that
/// passes at 08:00 today fails at 07:59 tomorrow.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Evening of the ramp's first day: the next alarm is 2026-09-26, 07:59.
  final evening = DateTime(2026, 9, 25, 22);

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  String hm(AlarmPolicy p) =>
      '${p.hour.toString().padLeft(2, '0')}:'
      '${p.minute.toString().padLeft(2, '0')}';

  test('armed the evening before, it uses the day it fires on', () async {
    // The whole point of evaluating the fire day: arming at 22:00 on the last
    // 08:00 day must already give tomorrow's 07:59, or the phone would ring
    // at yesterday's time every single day.
    final policy = await AlarmPolicy.load(now: evening);
    expect(hm(policy), '07:59');
    expect(policy.isOverridden, isFalse);
  });

  test('before the alarm on its own day, it is still today', () {
    final policy = AlarmPolicy.resolve(DateTime(2026, 10, 5, 3), null);
    expect(hm(policy), '07:57');
  });

  test('once today has fired, it is tomorrow, with today earned', () {
    // Saturday 07:57 has rung and been dismissed; Sunday counts it.
    final policy = AlarmPolicy.resolve(DateTime(2026, 10, 3, 7, 57), null, {
      '2026-10-03',
    });
    expect(hm(policy), '07:56');
  });

  test('past the floor it stays at 06:00', () {
    final earned = {
      for (var i = 0; i < 400; i++) rampDateKey(DateTime(2026, 10, 2 + i)),
    };
    expect(
      hm(AlarmPolicy.resolve(DateTime(2028, 12, 1, 12), null, earned)),
      '06:00',
    );
  });

  test('load reads the earned dates from storage', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      RampProgress.kEarnedKey: '["2026-10-03"]',
    });
    expect(hm(await AlarmPolicy.load(now: DateTime(2026, 10, 3, 22))), '07:56');
  });

  test('an earlier time is accepted and applied', () async {
    expect(await AlarmPolicy.setEarlier(6, 30, now: evening), isTrue);
    final policy = await AlarmPolicy.load(now: evening);
    expect(hm(policy), '06:30');
    expect(policy.isOverridden, isTrue);
    expect(policy.baselineHour * 60 + policy.baselineMinute, 7 * 60 + 59);
  });

  test('a later time is refused', () async {
    expect(await AlarmPolicy.setEarlier(9, 0, now: evening), isFalse);
    expect(hm(await AlarmPolicy.load(now: evening)), '07:59');
  });

  test('the ramp baseline itself is not an "earlier" time', () async {
    expect(await AlarmPolicy.setEarlier(7, 59, now: evening), isFalse);
    // 08:00 was the baseline yesterday; it is a minute late now.
    expect(await AlarmPolicy.setEarlier(8, 0, now: evening), isFalse);
    expect(await AlarmPolicy.setEarlier(7, 58, now: evening), isTrue);
  });

  test('an active override can only ratchet further down', () async {
    await AlarmPolicy.setEarlier(6, 0, now: evening);
    // 07:00 is earlier than the 07:59 baseline but LATER than the active
    // 06:00 override, so accepting it would buy the user an hour of sleep.
    expect(await AlarmPolicy.setEarlier(7, 0, now: evening), isFalse);
    expect(hm(await AlarmPolicy.load(now: evening)), '06:00');
    expect(await AlarmPolicy.setEarlier(5, 30, now: evening), isTrue);
    expect(hm(await AlarmPolicy.load(now: evening)), '05:30');
  });

  test('firing resets to the baseline (one-shot)', () async {
    await AlarmPolicy.setEarlier(5, 0, now: evening);
    await AlarmPolicy.resetAfterFire();
    final policy = await AlarmPolicy.load(now: evening);
    expect(hm(policy), '07:59');
    expect(policy.isOverridden, isFalse);
  });

  test('a stored value later than the baseline is ignored', () async {
    // The prefs store is not a trust boundary: a value that would weaken the
    // alarm must be rejected on read as well as on write.
    SharedPreferences.setMockInitialValues(<String, Object>{
      AlarmPolicy.kOverrideKey: 23 * 60,
    });
    final policy = await AlarmPolicy.load(now: evening);
    expect(hm(policy), '07:59');
    expect(policy.isOverridden, isFalse);
  });

  test('an override the ramp has caught up with lapses', () {
    // 07:58 was an early start on Saturday; Monday's ramp is already 07:57,
    // so the stale override would be a *later* alarm.
    final policy = AlarmPolicy.resolve(DateTime(2026, 9, 27, 22), 7 * 60 + 58);
    expect(hm(policy), '07:57');
    expect(policy.isOverridden, isFalse);
  });

  test('without a clock it resolves against now', () async {
    final policy = await AlarmPolicy.load();
    expect(policy.hour * 60 + policy.minute, lessThanOrEqualTo(8 * 60));
  });

  test(
    'early override firing on the same morning advances to tomorrow',
    () async {
      final morning = DateTime(2026, 10, 5, 5, 45);
      await AlarmPolicy.setEarlier(5, 45, now: DateTime(2026, 10, 4, 22));
      await AlarmPolicy.resetAfterFire(now: morning);
      final policy = await AlarmPolicy.load(now: morning);
      expect(hm(policy), '07:57');
      expect(policy.isOverridden, isFalse);
    },
  );

  test('setEarlier stores the day it fires on and an edit stamp', () async {
    expect(await AlarmPolicy.setEarlier(6, 30, now: evening), isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(AlarmPolicy.kOverrideDateKey), '2026-09-26');
    expect(
      prefs.getString(AlarmPolicy.kOverrideEditedKey),
      evening.toUtc().toIso8601String(),
    );
  });

  test('an earlier time already past today fires tomorrow', () async {
    // 07:50 with today's 07:59 still ahead: 06:00 is past, so it replaces
    // tomorrow's alarm, and its date must say so.
    final early = DateTime(2026, 9, 26, 7, 50);
    expect(await AlarmPolicy.setEarlier(6, 0, now: early), isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(AlarmPolicy.kOverrideDateKey), '2026-09-27');
    expect(hm(await AlarmPolicy.load(now: early)), '06:00');
  });

  test('an override dated for a morning already gone lapses', () async {
    // A restored override whose day passed before the reinstall must not
    // slide onto the next morning.
    SharedPreferences.setMockInitialValues(<String, Object>{
      AlarmPolicy.kOverrideKey: 6 * 60,
      AlarmPolicy.kOverrideDateKey: '2026-09-25',
    });
    final policy = await AlarmPolicy.load(now: evening);
    expect(hm(policy), '07:59');
    expect(policy.isOverridden, isFalse);
  });

  test('an undated override keeps meaning the next alarm', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      AlarmPolicy.kOverrideKey: 6 * 60,
    });
    expect(hm(await AlarmPolicy.load(now: evening)), '06:00');
  });

  test('resetAfterFire stamps the clear so it syncs', () async {
    await AlarmPolicy.setEarlier(5, 0, now: evening);
    final morning = DateTime(2026, 9, 26, 5);
    await AlarmPolicy.resetAfterFire(now: morning);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt(AlarmPolicy.kOverrideKey), isNull);
    expect(prefs.getString(AlarmPolicy.kOverrideDateKey), isNull);
    expect(
      prefs.getString(AlarmPolicy.kOverrideEditedKey),
      morning.toUtc().toIso8601String(),
    );
  });
}
