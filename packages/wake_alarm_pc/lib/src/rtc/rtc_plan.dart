/// Lets the clock wake this PC 10 minutes before the alarm of a workday.
///
/// It runs each quarter of an hour, all day, so the next morning is always
/// set when the PC goes down. On a free or sick day, and on a day without
/// penalty, the PC may sleep.
library;

import 'package:freedays/freedays.dart';
import 'package:wake_alarm_pc/src/base/event_memory.dart';
import 'package:wake_alarm_pc/src/base/local_iso.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';
import 'package:wake_alarm_pc/src/day/days_off.dart';
import 'package:wake_alarm_pc/src/day/workday_penalty.dart';
import 'package:wake_alarm_pc/src/pc_wake_mode.dart';
import 'package:wake_alarm_pc/src/rtc/rtc_alarm.dart';
import 'package:wake_alarm_pc/src/sync/alarm_source.dart';
import 'package:wake_alarm_pc/src/trigger.dart';

/// How long before the alarm the PC wakes.
const Duration wakeLead = Duration(minutes: 10);

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// The short name of [day].
String weekdayOf(Day day) => _weekdays[day.weekday - 1];

/// The next morning, when to wake for it, and whether to.
typedef Plan = ({Day target, DateTime wakeAt, bool arm, String reason});

/// Plans and sets.
class RtcPlan {
  /// Creates it.
  const new(this.home, this.alarms, this.daysOff, this.alarm);

  /// The log and the clock.
  final WakeHome home;

  /// Where the time of the alarm comes from.
  final AlarmSource alarms;

  /// The free and the sick days.
  final DaysOff daysOff;

  /// The clock of the hardware.
  final RtcAlarm alarm;

  /// The plan at [now]; with [pull] the sick days are read anew.
  Future<Plan> plan(DateTime now, {bool pull = false}) async {
    final wake = await alarms.today();
    DateTime wakeOn(Day day) => alarmOn(wake, day).subtract(wakeLead);
    var target = Day.of(now);
    if (!wakeOn(target).isAfter(now)) target += 1;
    final why = !isWorkday(target)
        ? '${weekdayOf(target)} is not a stick day'
        : await daysOff.isFree(target)
        ? 'free day'
        : await daysOff.isSick(target, pull: pull)
        ? 'sick day'
        : null;
    return (
      target: target,
      wakeAt: wakeOn(target),
      arm: why == null,
      reason: why ?? 'stick day',
    );
  }

  /// One run of the timer; false when the clock could not be set.
  ///
  /// It takes the penalty of a day back too that was marked sick later: no
  /// other job runs all day.
  Future<bool> arm(DateTime now) async {
    await WorkdayPenalty(home, daysOff).cancelForSickDay();
    final chosen = await plan(now, pull: true);
    final (:target, :wakeAt, arm: due, :reason) = chosen;
    final epoch = _epoch(wakeAt);
    final fields = {
      'target_date': '$target',
      'wake_at': localIso(wakeAt),
      'epoch': epoch,
      'mode': pcWakeMode(home),
    };
    final memory = EventMemory(home);
    if (!due) {
      memory.logChange('rtc_skip', '$target|$reason', reason, fields);
      await _release(chosen);
      return true;
    }
    final (ok, said) = await alarm.arm(epoch, '$target');
    if (ok) {
      final when = '${weekdayOf(Day.of(wakeAt))} ${clockText(wakeAt)}';
      memory.logChange('rtc_armed', '$epoch', 'wake at $when', fields);
    } else {
      memory.logChange(
        'rtc_skip',
        '$target|failed',
        'rtcwake failed: $said',
        fields,
      );
    }
    return ok;
  }

  Future<void> _release(Plan chosen) async {
    final ours = alarm.record;
    final result = ours == null ? null : await alarm.disarm(ours);
    if (ours == null || result == null) return;
    final (ok, said) = result;
    final fields = {'epoch': ours.epoch, 'target_date': ours.target};
    if (ok) {
      home.log.event(
        'rtc_disarmed',
        'cleared ${ours.target} (${chosen.reason})',
        {...fields, 'reason': chosen.reason},
      );
    } else {
      EventMemory(home).logChange(
        'rtc_skip',
        '${chosen.target}|disarm_failed',
        'rtcwake -m disable failed: $said',
        fields,
      );
    }
  }

  /// The plan as text; with [all] what the clock holds too.
  Future<String> describe(DateTime now, {bool all = false}) async {
    final (:target, :wakeAt, arm: due, :reason) = await plan(now);
    final (ours, pending) = (alarm.record, alarm.pending);
    final mine = ours == null ? 'none' : '${ours.epoch} for ${ours.target}';
    final when =
        '${Day.of(wakeAt)} ${clockText(wakeAt)} ${wakeAt.timeZoneName}';
    final verdict = due ? 'ARM' : 'skip';
    return [
      '$verdict $target ($reason): wake at $when epoch ${_epoch(wakeAt)}',
      if (!due && ours != null && alarm.holds(ours.epoch))
        'would disarm ours: $mine',
      if (all) ...[
        'rtc wakealarm: ${pending == null ? 'none' : _isoOf(pending)}',
        'armed by us: $mine',
        'mode: ${pcWakeMode(home)}',
      ],
    ].join('\n');
  }

  static int _epoch(DateTime at) => at.millisecondsSinceEpoch ~/ 1000;

  static String _isoOf(int epoch) =>
      localIso(DateTime.fromMillisecondsSinceEpoch(epoch * 1000));
}
