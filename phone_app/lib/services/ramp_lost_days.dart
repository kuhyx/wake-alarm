import 'dart:developer' as developer;

import 'package:wake_alarm_sync/services/free_day_pool.dart';
import 'package:wake_alarm_sync/services/sick_day_keep.dart';
import 'package:wake_alarm_sync/services/sick_day_pool.dart';

/// The source [loadLostDays] reads. Tests replace it
/// (`test/flutter_test_config.dart`): real file reads never complete under a
/// widget test's fake clock, and would hang the dismiss there.
Future<Set<String>> Function() lostDaysReader = readLostDays;

/// The dates whose alarm stands down, past ones included.
Future<Set<String>> loadLostDays() => lostDaysReader();

/// Every free day, and every sick day that does not keep the alarm.
///
/// Their ramp minute is not earned but moved to a later Tuesday
/// (`isMakeupDay`). An unreadable pool reads as empty: the ramp then holds on
/// Tuesday as it always did, and the alarm still arms. [openFree] and
/// [openSick] are for tests.
Future<Set<String>> readLostDays({
  Future<FreeDayPool> Function()? openFree,
  Future<SickDayPool> Function()? openSick,
}) async => {
  ...await readDayPool(
    'free-day',
    () async => (await (openFree ?? FreeDayPool.open)()).freeIsoDates(),
  ),
  ...await readDayPool(
    'sick-day',
    () async => (await (openSick ?? SickDayPool.open)()).standDownIsoDates(
      SickLocker.alarm,
    ),
  ),
};

/// The dates [read] returns, or none (logged) when the [pool] is unreadable.
Future<Set<String>> readDayPool(
  String pool,
  Future<List<String>> Function() read,
) async {
  try {
    return (await read()).toSet();
  } on Object catch (e) {
    developer.log('$pool pool unreadable: $e', name: 'WakeAlarmSync');
    return <String>{};
  }
}
