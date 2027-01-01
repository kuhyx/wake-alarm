/// What a morning earns: until when the other lock apps leave him alone.
///
/// - Nothing began today: until the alarm and 15 minutes more. To be up before
///   the alarm is the goal; a phone that was shut off at the alarm locks then.
/// - A live morning: 90 minutes from its start, at most until 09:30. So an
///   early alarm that is given up does not bank hours.
/// - Ended by then: until 11:00. Ended later, or failed: nothing.
/// - Dismissed away from home by 09:30, where there are no tags: until 11:00;
///   outside Warsaw the workout waits until 17:30.
library;

import 'package:python_compat/python_compat.dart';
import 'package:wake_alarm_pc/src/base/local_iso.dart';
import 'package:wake_alarm_pc/src/base/wake_log.dart';
import 'package:wake_alarm_pc/src/phone/phone_events.dart';
import 'package:wake_alarm_pc/src/phone/session_record.dart';

/// How long a live morning may take, at most until [liveEnd].
const liveGrace = Duration(minutes: 90);

/// The latest end of a live morning.
const (int, int) liveEnd = (9, 30);

/// Until when a morning ended in time keeps the PC open.
const (int, int) earnedEnd = (11, 0);

/// How long after the alarm a day without a morning stays open.
const graceOfNone = Duration(minutes: 15);

const (int, int) _farWorkoutEnd = (17, 30);

/// The time [clock] on [day]; null when [day] is not a day.
DateTime? clockOn(String day, (int, int) clock) {
  final date = Day.tryParse(day);
  if (date == null) return null;
  return DateTime(date.year, date.month, date.day, clock.$1, clock.$2);
}

/// Until when [record] keeps the PC open; null when it earned nothing.
DateTime? exemptUntil(SessionRecord record, WakeLog log) {
  final started = localInstant(record.startedAt);
  final latest = clockOn(record.date, liveEnd);
  if (started == null || latest == null) {
    log.info('The start ${record.startedAt} is not readable; nothing earned');
    return null;
  }
  final honest = started.add(liveGrace);
  final end = honest.isBefore(latest) ? honest : latest;
  if (record.outcome == 'failed') return null;
  if (record.outcome == 'in_progress') return end;
  final finished = localInstant(record.finishedAt);
  if (finished == null) {
    log.info('The end ${record.finishedAt} is not readable; nothing earned');
    return null;
  }
  if (finished.isAfter(end)) {
    log.info('The morning ended $finished, after $end; nothing earned');
    return null;
  }
  return clockOn(record.date, earnedEnd);
}

/// The body of the file for [record] of [today], or for a day without one.
///
/// A null [alarm] is not known, and earns nothing. [upAwayAt] is when he got
/// up away from home, and [far] that it was outside Warsaw.
Map<String, Object?> sessionEntry(
  SessionRecord? record,
  WakeLog log, {
  required String today,
  required double refreshedAt,
  (int, int)? alarm,
  DateTime? upAwayAt,
  bool far = false,
}) {
  if (record == null) {
    final away =
        upAwayAt != null && !upAwayAt.isAfter(clockOn(today, liveEnd)!);
    final until = away
        ? clockOn(today, earnedEnd)
        : alarm == null
        ? null
        : clockOn(today, alarm)!.add(graceOfNone);
    return {
      'date': today,
      'outcome': away ? 'away' : 'none',
      'started_at': null,
      'finished_at': null,
      'energy': null,
      'weight_kg': null,
      're_rings': 0,
      'device_id': '',
      'published_at': null,
      'refreshed_at': refreshedAt,
      'next_step': null,
      if (until != null) 'exempt_until': localIso(until),
      if (away && far)
        'workout_exempt_until': localIso(clockOn(today, _farWorkoutEnd)!),
    };
  }
  final until = exemptUntil(record, log);
  return {
    'date': record.date,
    'outcome': record.outcome,
    'started_at': record.startedAt,
    'finished_at': record.finishedAt,
    'energy': record.energy,
    'weight_kg': record.weight,
    're_rings': record.reRings,
    'device_id': record.device,
    'published_at': record.publishedAt,
    'refreshed_at': refreshedAt,
    'next_step': record.finished ? null : record.nextStep,
    if (until != null) 'exempt_until': localIso(until),
  };
}
