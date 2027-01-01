/// What the reminder says while the morning is not over: one dot for each step
/// and when the locks come back.
library;

import 'package:python_compat/python_compat.dart';
import 'package:wake_alarm_pc/src/base/local_iso.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';
import 'package:wake_alarm_pc/src/phone/session_record.dart';

/// The text, or why there is none.
typedef StripVerdict = ({String? text, String reason});

/// The dots for the next step [label]; empty when there is no such step.
String dotsFor(Object? label) {
  final labels = [...sessionLegs.values];
  final at = label is String ? labels.indexOf(label) : -1;
  if (at < 0) return '';
  return [
    for (var step = 0; step < labels.length; step++)
      switch (step - at) {
        < 0 => '●',
        0 => '◉',
        _ => '○',
      },
  ].join(' ');
}

/// Judges [entry], the file of the morning; null is no file.
StripVerdict stripVerdict(WakeHome home, Map<String, Object?>? entry) {
  StripVerdict none(String reason) => (text: null, reason: reason);
  if (entry == null) return none('no morning session file');
  if (!home.integrity.verify(entry)) {
    return none('the morning session is unsigned or changed');
  }
  if (entry['date'] != '${home.today()}') {
    return none('the morning session is of ${entry['date']}, not today');
  }
  if (entry['outcome'] != 'in_progress') {
    return none('the morning session is ${entry['outcome']}');
  }
  final end = entry['exempt_until'];
  final until = end is String ? pythonInstantOf(end) : null;
  // A time without a zone is no promise of who signed it.
  if (until == null || !until.isUtc) {
    return none('the morning session has no good exempt_until: $end');
  }
  if (!home.now().isBefore(until)) {
    return none('the exemption ended at ${localIso(until)}');
  }
  final clock = localIso(until).substring(11, 16);
  final dots = dotsFor(entry['next_step']);
  return (text: [if (dots.isNotEmpty) dots, '◷ $clock'].join(' '), reason: '');
}
