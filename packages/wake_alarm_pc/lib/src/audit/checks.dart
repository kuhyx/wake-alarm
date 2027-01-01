/// The checks of the audit: what should have happened, and what did.
library;

import 'package:python_compat/python_compat.dart';
import 'package:wake_alarm_pc/src/audit/evidence.dart';
import 'package:wake_alarm_pc/src/audit/penalty_checks.dart';
import 'package:wake_alarm_pc/src/rtc/rtc_plan.dart';
import 'package:wake_alarm_pc/src/trigger.dart';

const _goodStops = {'session_started', 'cap', 'free_day', 'sick_day', 'away'};

// Firings of the phone that are not the ring of the morning.
const _otherRings = {'free_day', 'sick_day', 'rering', 'resume'};

/// All checks, in the order of the report.
List<Check> runChecks(Evidence facts) => [
  (
    name: 'alarm known',
    ok: true,
    detail: '${clockText(facts.alarmAt)} (${facts.alarmFrom})',
  ),
  _push(facts),
  _clock(facts),
  _up(facts),
  _ring(facts),
  _stops(facts),
  penaltyCheck(facts),
  lockdownCheck(facts),
];

/// What went wrong, for the top of the report.
List<String> flagsOf(List<Check> checks) => [
  for (final (:name, :ok, :detail) in checks)
    if (ok == false) 'MISMATCH $name: $detail',
];

Check _push(Evidence facts) {
  const name = 'phone pushed to Firebase';
  final last = facts.lastPush;
  if (last == null) {
    return (
      name: name,
      ok: null,
      detail: 'could not check: no dated phone write readable',
    );
  }
  final age = facts.now.difference(last);
  final hours = pythonFixed(
    age.inMicroseconds / Duration.microsecondsPerHour,
    0,
  );
  return (
    name: name,
    ok: age <= const Duration(days: 1),
    detail: 'last write ${Day.of(last)} ${clockText(last)}, $hours h ago',
  );
}

Check _clock(Evidence facts) {
  const name = 'RTC armed the night before';
  if (facts.dayOff case final why?) return (name: name, ok: null, detail: why);
  final armed = facts.pc
      .where((e) => e.name == 'rtc_armed')
      .where((e) => e.fields['target_date'] == '${facts.day}')
      .lastOrNull;
  return (
    name: name,
    ok: armed != null,
    detail: armed == null
        ? 'no rtc_armed for this day'
        : '${armed.fields['wake_at']} (logged ${clockText(armed.at)})',
  );
}

Check _up(Evidence facts) {
  const name = 'PC up by A';
  final alarm = facts.alarmAt;
  if (facts.dayOff case final why?) {
    final detail = why == 'sick day' ? why : 'not a stick day or no alarm';
    return (name: name, ok: null, detail: detail);
  }
  final up = facts.ups
      .where((up) => Day.of(up.at) == facts.day && !up.at.isAfter(alarm))
      .lastOrNull;
  if (up != null) {
    return (
      name: name,
      ok: true,
      detail: '${up.kind} at ${secondsText(up.at)}',
    );
  }
  final from = alarm.subtract(wakeLead + const Duration(minutes: 5));
  final alive = facts.seen
      .where((at) => !at.isBefore(from) && !at.isAfter(alarm))
      .firstOrNull;
  return (
    name: name,
    ok: alive != null,
    detail: alive == null
        ? 'no boot, resume or PC event by ${clockText(alarm)}'
        : 'already up (logged at ${clockText(alive)})',
  );
}

Check _ring(Evidence facts) {
  const name = 'something rang';
  if (facts.freeDay || facts.sickDay) {
    final detail = facts.freeDay ? 'free day' : 'sick day';
    return (name: name, ok: null, detail: detail);
  }
  final phone =
      facts.phoneRang ||
      facts.phoneOn().any(
        (e) => switch (e.kind) {
          'ring_screen_opened' || 'ring_started_published' => true,
          'alarm_fired' => !_otherRings.contains(e.data['reason']),
          _ => false,
        },
      );
  final rang = [
    if (phone) 'phone',
    if (facts.pcOn('fallback_ring_start').isNotEmpty) 'PC fallback',
  ];
  return (
    name: name,
    ok: rang.isNotEmpty,
    detail: rang.isEmpty
        ? 'no ring_started and no fallback ring'
        : rang.join(' + '),
  );
}

Check _stops(Evidence facts) {
  const name = 'fallback stopped correctly';
  final starts = facts.pcOn('fallback_ring_start').length;
  if (starts == 0) {
    return (name: name, ok: null, detail: 'fallback did not ring');
  }
  final why = [
    for (final event in facts.pcOn('fallback_ring_stop'))
      pythonStrOf(event.fields['stop_reason']),
  ];
  final ok = why.length >= starts && _goodStops.contains(why.last);
  final all = why.isEmpty ? 'none' : why.join(', ');
  return (
    name: name,
    ok: ok,
    detail: ok ? all : '$starts start(s), stops: $all',
  );
}

/// The time of [at], as `07:05:09`.
String secondsText(DateTime at) =>
    '${clockText(at)}:${'${at.toLocal().second}'.padLeft(2, '0')}';
