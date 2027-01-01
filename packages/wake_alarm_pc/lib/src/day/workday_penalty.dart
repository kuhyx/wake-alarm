/// A missed Tuesday, Wednesday or Thursday costs the ease of the next day.
///
/// On these days he leaves for work, so a locked PC does not matter to him.
/// screen-locker and leetcode-guard read the file: when `penalty_date` is
/// today, they give no discount.
library;

import 'dart:io';

import 'package:freedays/freedays.dart';
import 'package:wake_alarm_pc/src/base/signed_file.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';
import 'package:wake_alarm_pc/src/day/days_off.dart';
import 'package:wake_alarm_pc/src/phone/phone_events.dart';
import 'package:wake_alarm_pc/src/phone/phone_log.dart';

/// Whether [entry], the file of today, is a morning that he missed.
///
/// A morning that did not begin is missed only after its time of grace. One
/// that ended late is not: he was up.
bool isMiss(Map<String, Object?> entry, DateTime now) =>
    switch (entry['outcome']) {
      'failed' => true,
      'none' => switch (localInstant(entry['exempt_until'])) {
        final until? => !now.isBefore(until),
        null => false,
      },
      _ => false,
    };

/// Writes and takes back the penalty.
class WorkdayPenalty {
  /// Creates it.
  const new(this.home, this.daysOff);

  /// The file, the clock and the log.
  final WakeHome home;

  /// The free and the sick days.
  final DaysOff daysOff;

  /// The day whose miss is on disk; null without a penalty.
  Day? get issued {
    try {
      final body = jsonOrNull(home.workdayPenalty.readAsStringSync());
      return switch (body) {
        {'issued_date': final String day} => Day.tryParse(day),
        _ => null,
      };
    } on FileSystemException {
      return null;
    }
  }

  /// Takes the penalty back when its morning is a sick day by now.
  Future<bool> cancelForSickDay() async {
    final day = issued;
    if (day == null || !await daysOff.isSick(day)) return false;
    try {
      home.workdayPenalty.deleteSync();
    } on FileSystemException catch (error) {
      home.warn('The penalty was NOT taken back: $error');
      return false;
    }
    home.log.event('penalty_cancelled', 'sick day for $day', {
      'issued_date': '$day',
      'cause': 'sick_day',
    });
    return true;
  }

  /// Why today gets no penalty; null when it does.
  Future<String?> skipReason(
    Map<String, Object?> entry, {
    bool upAway = false,
  }) async {
    final today = home.today();
    if (await daysOff.isFree(today)) return 'free day';
    if (!isWorkday(today)) return 'not a stick day';
    if (await daysOff.isSick(today)) return 'sick day';
    if (upAway) return 'dismissed away';
    return isMiss(entry, home.now()) ? null : 'no miss';
  }

  /// Writes the penalty of tomorrow when [entry] is a miss; whether it did.
  ///
  /// The pool of sick days is pulled once more before the first write of the
  /// day, for a day that was marked on the phone just now. [upAway]: he got up
  /// away from home, where no morning can begin.
  Future<bool> apply(Map<String, Object?> entry, {bool upAway = false}) async {
    if (await skipReason(entry, upAway: upAway) != null) return false;
    final today = home.today();
    final isFirst = issued != today;
    if (isFirst && await daysOff.isSick(today, pull: true)) return false;
    final body = {'penalty_date': '${today + 1}', 'issued_date': '$today'};
    if (!writeSigned(home, home.workdayPenalty, body, what: 'the penalty')) {
      return false;
    }
    if (isFirst) {
      home.log.event('penalty_written', 'penalty for ${today + 1}', {
        'penalty_date': '${today + 1}',
        'issued_date': '$today',
        'outcome': entry['outcome'],
      });
    }
    return true;
  }
}
