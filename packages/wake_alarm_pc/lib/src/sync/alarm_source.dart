/// The alarm of today: a fresh cache, the phone, an old cache, or 08:00.
///
/// What the phone said more than 14 days ago counts nowhere: once it stopped
/// publishing, and the PC took its last time for three weeks.
library;

import 'package:wake_alarm_pc/src/base/state_file.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';
import 'package:wake_alarm_pc/src/phone/alarm_time.dart';
import 'package:wake_alarm_pc/src/sync/phone_store.dart';

/// The hour of the alarm when nothing is known, and the latest there is: the
/// phone has the same one and can only move it earlier.
const int baselineHour = 8;

/// How long a read alarm is used before the next read.
const Duration cacheLife = Duration(minutes: 5);

const int _lapse = 14 * 24 * 60 * 60;

/// A time of the day and where it came from.
class Alarm {
  /// Creates it.
  const new(this.hour, this.minute, this.source);

  /// The hour.
  final int hour;

  /// The minute.
  final int minute;

  /// `remote`, `cache`, `stale-cache` or `fallback`.
  final String source;

  /// Whether it is later than it can be: the record is old or changed.
  bool get isTooLate => hour * 60 + minute > baselineHour * 60;

  /// The time, at most 08:00.
  (int, int) get clamped => isTooLate ? (baselineHour, 0) : (hour, minute);

  @override
  String toString() =>
      '${'$hour'.padLeft(2, '0')}:${'$minute'.padLeft(2, '0')} ($source)';
}

/// Finds the alarm. It always answers.
class AlarmSource {
  /// Creates it.
  const new(this.phone);

  /// Where the phone publishes.
  final PhoneStore phone;

  WakeHome get _home => phone.home;

  StateFile get _file =>
      StateFile(_home, _home.alarmCache, what: 'the cache of the alarm');

  /// The alarm; a cache younger than [maxAge] needs no network.
  Future<Alarm> today({Duration maxAge = cacheLife}) async {
    final cached = _cached();
    if (cached != null) {
      final age = _home.seconds - cached.readAt;
      if (age < maxAge.inSeconds) {
        return Alarm(cached.hour, cached.minute, 'cache');
      }
    }
    if (await phone.alarm() case final alarm? when !_lapsed(alarm.setAt)) {
      _file.write({
        'hour': alarm.hour,
        'minute': alarm.minute,
        'fetched_at': _home.seconds,
        'published_at': alarm.setAt,
      });
      return Alarm(alarm.hour, alarm.minute, 'remote');
    }
    if (cached != null) {
      _home.log.info('The phone cannot be read; using the old alarm');
      return Alarm(cached.hour, cached.minute, 'stale-cache');
    }
    _home.log.info('No alarm is known; using 0$baselineHour:00');
    return const Alarm(baselineHour, 0, 'fallback');
  }

  /// An unknown age is not old: an alarm must not be lost for that.
  bool _lapsed(double? setAt) {
    final old = setAt != null && _home.seconds - setAt > _lapse;
    if (old) _home.log.info('The phone has not published for 14 days');
    return old;
  }

  ({int hour, int minute, double readAt})? _cached() {
    if (_file.read()
        case {
              'hour': final int hour,
              'minute': final int minute,
              'fetched_at': final num readAt,
            } &&
            final json
        when isClock(hour, minute)) {
      final setAt = switch (json['published_at']) {
        final num at => at.toDouble(),
        _ => null,
      };
      if (_lapsed(setAt)) return null;
      return (hour: hour, minute: minute, readAt: readAt.toDouble());
    }
    return null;
  }
}
