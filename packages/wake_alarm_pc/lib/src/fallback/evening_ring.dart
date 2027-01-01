/// The ring of 21:00, when the notifications of the phone are off.
///
/// Without them the phone cannot ring tomorrow, and no policy can lock that
/// switch. In the evening he can still turn it on.
library;

import 'package:python_compat/python_compat.dart';
import 'package:wake_alarm_pc/src/base/event_memory.dart';
import 'package:wake_alarm_pc/src/base/local_iso.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';
import 'package:wake_alarm_pc/src/day/days_off.dart';
import 'package:wake_alarm_pc/src/fallback/morning_rules.dart';
import 'package:wake_alarm_pc/src/fallback/ring_desk.dart';
import 'package:wake_alarm_pc/src/fallback/ring_latch.dart';
import 'package:wake_alarm_pc/src/phone/phone_log.dart';
import 'package:wake_alarm_pc/src/phone/phone_view.dart';
import 'package:wake_alarm_pc/src/sync/phone_store.dart';

/// Whether a ring of the evening may begin at [now].
bool inEvening(DateTime now) => now.hour == 21;

const _event = 'evening_ring';

/// What one decision needs. [dayOff] is why tomorrow has no alarm.
typedef EveningFacts = ({
  DateTime now,
  String? dayOff,
  RingRecord? ring,
  DateTime? offSince,
  bool reachable,
});

/// Why the ring must stop, or not begin; null to ring.
String? eveningStopReason(EveningFacts facts) {
  if (facts.dayOff != null) return facts.dayOff;
  if (facts.ring?.isCapped(facts.now) ?? false) return cap;
  if (facts.offSince != null) return null;
  return facts.reachable ? 'notifications_on' : 'firebase_unreachable';
}

/// Looks, decides and rings.
class EveningRing {
  /// Creates it.
  const new(this.home, this.phone, this.daysOff, this.desk);

  /// The clock and the log.
  final WakeHome home;

  /// Where the phone publishes.
  final PhoneStore phone;

  /// The free and the sick days.
  final DaysOff daysOff;

  /// What rings.
  final RingDesk desk;

  RingLatch get _latch => RingLatch(home, home.eveningRing);

  /// The facts at [now]. With [pull] the sick days are read anew; [planted]
  /// takes the place of Firebase.
  Future<EveningFacts> look(
    DateTime now, {
    required bool pull,
    List<Published>? planted,
  }) async {
    final today = Day.of(now);
    final dayOff = await daysOff.isFree(today + 1)
        ? 'free_tomorrow'
        : await daysOff.isSick(today + 1, pull: pull)
        ? 'sick_tomorrow'
        : null;
    final ring = _latch.of('$today');
    final isKnown = dayOff != null || (ring?.isCapped(now) ?? false);
    final logs = isKnown ? null : planted ?? await phone.fetch();
    return (
      now: now,
      dayOff: dayOff,
      ring: ring,
      offSince: logs == null
          ? null
          : PhoneView.of(phoneLogsOf(logs, home.log))
                .notificationsOffSince('$today'),
      reachable: isKnown || logs != null,
    );
  }

  /// One run of the timer between 21:00 and 21:59.
  Future<Decision> tick(DateTime now) async {
    final facts = await look(now, pull: true);
    final decision = _decide(facts);
    final (ring: rings, :reason) = decision;
    EventMemory(home).logChange(
      'evening_tick',
      '${Day.of(now)}|${rings ? 'True' : 'False'}|$reason',
      '${rings ? 'ring' : 'quiet'}: $reason',
      {'ring': rings, 'reason': reason, 'reachable': facts.reachable},
    );
    final ring = facts.ring;
    if (rings) {
      final off = facts.offSince!;
      await desk.ring(
        _event,
        reason,
        () => _poll(off),
        now: now,
        fields: {'off_since': localIso(off)},
        latch: _latch,
        before: ring,
      );
    } else if (ring != null && ring.isOpen) {
      desk.close(_event, _latch, ring, reason);
    }
    return decision;
  }

  /// What [tick] would do at [now].
  Future<String> dryRun(DateTime now, [List<Published>? planted]) async {
    final facts = await look(now, pull: false, planted: planted);
    return '${verdictLine(now, _decide(facts))}\n'
        '  evening check: tomorrow_off=${facts.dayOff} '
        'firebase=${facts.reachable ? 'ok' : 'UNREACHABLE'} '
        'off_since=${facts.offSince}\n'
        '  latch=${facts.ring}';
  }

  Decision _decide(EveningFacts facts) {
    final stop = eveningStopReason(facts);
    return (ring: stop == null, reason: stop ?? 'notifications_off');
  }

  /// Without the network they still count as off, so it rings on.
  Future<String?> _poll(DateTime offSince) async {
    final (:now, :dayOff, :ring, offSince: seen, :reachable) = await look(
      home.now(),
      pull: true,
    );
    return eveningStopReason((
      now: now,
      dayOff: dayOff,
      ring: ring,
      offSince: reachable ? seen : offSince,
      reachable: true,
    ));
  }
}

/// The first line of a dry run.
String verdictLine(DateTime now, Decision decision) {
  String two(int number) => '$number'.padLeft(2, '0');
  return '${Day.of(now)} ${two(now.hour)}:${two(now.minute)} — '
      '${decision.ring ? 'WOULD RING' : 'quiet'}: ${decision.reason}';
}
