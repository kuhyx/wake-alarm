/// Starts the morning routine at the time of the alarm; runs each minute.
///
/// It starts the routine, never the alarm unit: the routine runs the alarm and
/// then the workout lock, so the two do not fight for the screen.
library;

import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:wake_alarm_pc/src/base/local_iso.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';
import 'package:wake_alarm_pc/src/day/days_off.dart';
import 'package:wake_alarm_pc/src/ring/commands.dart';
import 'package:wake_alarm_pc/src/sync/alarm_source.dart';
import 'package:wake_alarm_pc/src/trigger_latch.dart';

const _unit = 'morning-routine.service';

// For a PC that slept, or started late.
const _window = Duration(minutes: 60);

const _sevenHelper = '/usr/local/lib/wake-alarm/seven_latch.sh';

/// Decides and starts.
class Trigger {
  /// Creates it; tests pass a [sevenFrom] of their own.
  new(
    this.home, {
    required this.alarms,
    required this.daysOff,
    required this.commands,
    File? sevenFrom,
  }) : sevenFrom = sevenFrom ?? File('/etc/wake-alarm/seven_from');

  /// The clock and the log.
  final WakeHome home;

  /// Where the time of the alarm comes from.
  final AlarmSource alarms;

  /// The free and the sick days.
  final DaysOff daysOff;

  /// What starts the unit.
  final Commands commands;

  /// Since when the PC goes down at 22:00. Only root can write it.
  final File sevenFrom;

  /// Whether the routine is due now, and why or why not.
  Future<(bool, String)> decide(Alarm alarm) async {
    final now = home.now();
    final today = Day.of(now);
    if (await daysOff.isFree(today)) return (false, 'free day');
    if (await daysOff.isSick(today)) return (false, 'sick day');
    if (TriggerLatch(home).firedToday) return (false, 'already fired today');
    final at = alarmOn(alarm, today);
    if (now.isBefore(at)) return (false, 'alarm $alarm is still ahead');
    if (!now.isBefore(at.add(_window))) {
      return (
        false,
        'alarm $alarm passed over ${_window.inMinutes} minutes ago — '
            'window closed',
      );
    }
    return (true, 'alarm $alarm is due (since ${clockText(at)})');
  }

  /// One run of the timer.
  Future<void> tick() async {
    final alarm = await _alarm();
    final (due, reason) = await decide(alarm);
    await _latchSeven(alarm);
    if (!due) return;
    if (!const {'remote', 'cache'}.contains(alarm.source)) {
      home.warn('The phone could not be read; this alarm is ${alarm.source}');
    }
    home.warn('Starting $_unit: $reason');
    final (ok, said) = await commands.run([
      'systemctl', '--user', 'start', _unit, //
    ]);
    if (!ok) {
      home.warn('$_unit did NOT start: $said');
      return;
    }
    TriggerLatch(home).save(localIso(home.clock()));
  }

  /// What [tick] would do now.
  Future<String> dryRun() async {
    final (due, reason) = await decide(await _alarm());
    final now = home.now();
    return '${Day.of(now)} ${clockText(now)} — '
        '${due ? 'WOULD FIRE' : 'not firing'}: $reason';
  }

  Future<Alarm> _alarm() async {
    final alarm = await alarms.today();
    if (!alarm.isTooLate) return alarm;
    final (hour, minute) = alarm.clamped;
    final used = Alarm(hour, minute, 'clamped-${alarm.source}');
    home.warn('The alarm $alarm is too late, so it is old or changed: $used');
    return used;
  }

  /// At the first alarm of the phone at 07:00 or earlier, lets root write down
  /// that the PC goes down at 22:00 from tomorrow on.
  Future<void> _latchSeven(Alarm alarm) async {
    if (!const {'remote', 'cache'}.contains(alarm.source)) return;
    if (alarm.hour * 60 + alarm.minute > 7 * 60) return;
    if (sevenFrom.existsSync()) return;
    final (ok, said) = await commands.run(['sudo', '-n', _sevenHelper]);
    home.warn(
      ok
          ? 'The alarm is $alarm: the PC goes down at 22:00 from tomorrow'
          : 'The alarm is $alarm, but the 22:00 was NOT set: $said',
    );
  }
}

/// The instant of [alarm] on [day]: local time, and 08:00 at the latest.
DateTime alarmOn(Alarm alarm, Day day) {
  final (hour, minute) = alarm.clamped;
  return DateTime(day.year, day.month, day.day, hour, minute);
}

/// The hour and the minute of [at], as `07:05`.
String clockText(DateTime at) {
  final local = at.toLocal();
  return '${'${local.hour}'.padLeft(2, '0')}:'
      '${'${local.minute}'.padLeft(2, '0')}';
}
