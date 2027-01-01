/// The one place that asks the shared sick days and free days.
///
/// On both the alarm does not ring. On a sick day one may keep it. A pool that
/// cannot be read holds no days, so the alarm rings.
library;

import 'dart:io';

import 'package:freedays/freedays.dart';
import 'package:sickdays/sickdays.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';

/// Both pools.
class DaysOff {
  /// The pools under the home folder; tests pass their own [pull].
  new(WakeHome home, {Future<bool> Function()? pull})
    : this.of(
        sick: SickDays(
          directory: Directory('${home.home}/.local/share/sickdays'),
          clock: home.clock,
          log: home.warn,
        ),
        free: FreeDays(
          directory: Directory('${home.home}/.local/share/freedays'),
          clock: home.clock,
          log: home.warn,
        ),
        pull: pull,
      );

  /// Over given pools.
  new of({
    required this.sick,
    required this.free,
    Future<bool> Function()? pull,
  }) : _pull = pull ?? sick.pool.syncQuietly;

  /// The sick days.
  final SickDays sick;

  /// The free days.
  final FreeDays free;

  final Future<bool> Function() _pull;

  /// Whether [day] is a free day.
  Future<bool> isFree(Day day) => free.isFreeDay(day);

  /// Whether [day] is a sick day without the alarm. With [pull] the pool is
  /// first brought up to date; that writes, so a dry run must not.
  Future<bool> isSick(Day day, {bool pull = false}) async {
    if (pull) await _pull();
    return await sick.standsDown(Locker.alarm, day);
  }
}
