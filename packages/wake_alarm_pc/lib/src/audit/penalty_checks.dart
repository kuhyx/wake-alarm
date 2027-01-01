/// Whether the PC and the phone agree about a miss and what it costs.
///
/// The phone may judge a morning up to five days later. So what counts is the
/// `date` in its `stick_check`, not when it wrote that.
library;

import 'package:python_compat/python_compat.dart';
import 'package:wake_alarm_pc/src/audit/evidence.dart';
import 'package:wake_alarm_pc/src/phone/phone_events.dart';

/// On which day the phone judged this morning a miss; null if it did not.
Day? missJudgedOn(Evidence facts) {
  final day = facts.day;
  for (final event in facts.phone) {
    if (event.kind == 'stick_check' &&
        event.data['date'] == '$day' &&
        event.data['verdict'] == 'miss') {
      final at = event.instant;
      return at == null ? day : Day.of(at);
    }
  }
  return facts.stick?.lastMiss == '$day' ? day : null;
}

/// The penalty of this PC.
Check penaltyCheck(Evidence facts) {
  const name = 'penalty consistent';
  if (facts.sickDay) {
    final ok = facts.penaltyOf != facts.day;
    return (
      name: name,
      ok: ok,
      detail: ok
          ? 'sick day: no penalty'
          : 'sick day, but the penalty is on disk',
    );
  }
  if (facts.dayOff case final why?) return (name: name, ok: null, detail: why);
  final isWritten = facts.pcOn('penalty_written').isNotEmpty;
  if (!isWritten && missJudgedOn(facts) != null) {
    return (
      name: name,
      ok: false,
      detail: 'phone counted a miss, PC wrote none',
    );
  }
  return (
    name: name,
    ok: true,
    detail: isWritten ? 'penalty written' : 'no miss, no penalty',
  );
}

/// The lock of the phone.
Check lockdownCheck(Evidence facts) {
  const name = 'lockdown consistent';
  Check say(bool? ok, String detail) => (name: name, ok: ok, detail: detail);
  List<PhoneEvent> sentOn(Day day) => [
    for (final event in facts.phoneOn(day))
      if (event.kind == 'lockdown_sent') event,
  ];
  final judged = missJudgedOn(facts);
  final sent = judged == null ? const <PhoneEvent>[] : sentOn(judged);
  if (facts.sickDay) {
    return sent.isEmpty
        ? say(null, 'sick day')
        : say(false, 'sick day, but lockdown_sent');
  }
  if (judged == null) {
    return sentOn(facts.day).isEmpty
        ? say(null, 'no miss')
        : say(false, 'lockdown_sent without a recorded miss');
  }
  if (sent.isEmpty) {
    // So late that the lock would be over, the phone sends none.
    return judged > facts.day
        ? say(true, 'miss caught up on $judged; lockdown may have expired')
        : say(false, 'phone judged a miss, no lockdown_sent');
  }
  final until = pythonStrOf(sent.last.data['until']);
  final stick = facts.stick;
  if (stick?.lastMiss == '${facts.day}' && until != '${stick?.lockedThrough}') {
    return say(
      false,
      'lockdown_sent until $until, '
      'stick_state locked_through ${pythonStrOf(stick?.lockedThrough)}',
    );
  }
  return say(true, 'until $until');
}
