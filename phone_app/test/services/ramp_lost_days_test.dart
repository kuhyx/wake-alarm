import 'package:flutter_test/flutter_test.dart';
import 'package:wake_alarm_sync/services/free_day_pool.dart';
import 'package:wake_alarm_sync/services/ramp_lost_days.dart';
import 'package:wake_alarm_sync/services/sick_day_keep.dart';
import 'package:wake_alarm_sync/services/sick_day_pool.dart';

import '../fake_day_pool_store.dart';

void main() {
  final today = DateTime(2027);

  Future<FreeDayPool> free() async {
    final pool = await FreeDayPool.open(
      persistence: MemPersistence(),
      deviceId: 'phone',
    );
    await pool.mark(DateTime(2027, 1, 2), now: today);
    return pool;
  }

  Future<SickDayPool> sick() async {
    final pool = await SickDayPool.open(
      persistence: MemPersistence(),
      deviceId: 'phone',
    );
    await pool.add(DateTime(2027, 1, 3), isFree: (_) => false, now: today);
    await pool.add(
      DateTime(2027, 1, 4),
      isFree: (_) => false,
      now: today,
      keep: [SickLocker.alarm],
    );
    return pool;
  }

  test(
    'free and sick days are lost; one that keeps the alarm is not',
    () async {
      expect(await readLostDays(openFree: free, openSick: sick), {
        '2027-01-02',
        '2027-01-03',
      });
    },
  );

  test(
    'an unreadable pool loses nothing and does not hide the other',
    () async {
      final lost = await readLostDays(
        openFree: () => throw StateError('no storage'),
        openSick: sick,
      );
      expect(lost, {'2027-01-03'});
    },
  );
}
