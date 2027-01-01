/// The PC rings when the phone did not wake him; runs each minute.
///
/// It rings in this same process until there is a reason to stop, and the
/// timer waits for it. What Firebase does not answer counts as not done: then
/// it rings.
library;

import 'package:python_compat/python_compat.dart';
import 'package:wake_alarm_pc/src/base/event_memory.dart';
import 'package:wake_alarm_pc/src/base/local_iso.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';
import 'package:wake_alarm_pc/src/day/days_off.dart';
import 'package:wake_alarm_pc/src/fallback/evening_ring.dart';
import 'package:wake_alarm_pc/src/fallback/morning_rules.dart';
import 'package:wake_alarm_pc/src/fallback/ring_desk.dart';
import 'package:wake_alarm_pc/src/fallback/ring_latch.dart';
import 'package:wake_alarm_pc/src/phone/phone_log.dart';
import 'package:wake_alarm_pc/src/phone/phone_view.dart';
import 'package:wake_alarm_pc/src/phone/session_record.dart';
import 'package:wake_alarm_pc/src/ring/ring_probe.dart';
import 'package:wake_alarm_pc/src/sync/alarm_source.dart';
import 'package:wake_alarm_pc/src/trigger.dart';

const _event = 'fallback_ring';
const _settled = 'fallback_settled';

/// The facts, and whether Firebase answered.
typedef Look = ({MorningFacts facts, bool reachable});

/// Looks, decides and rings.
class MorningRing {
  /// Creates it.
  const new(this.home, this.alarms, this.daysOff, this.desk);

  /// The clock and the log.
  final WakeHome home;

  /// Where the time of the alarm comes from, and the phone.
  final AlarmSource alarms;

  /// The free and the sick days.
  final DaysOff daysOff;

  /// What rings.
  final RingDesk desk;

  RingLatch get _latch => RingLatch(home, home.fallbackRing);

  EventMemory get _memory => EventMemory(home);

  /// The facts at [now]. With [pull] the sick days are read anew, which a dry
  /// run must not do; [planted] takes the place of Firebase.
  Future<Look> look(
    DateTime now, {
    required bool pull,
    List<Published>? planted,
  }) async {
    final today = Day.of(now);
    final day = '$today';
    final ring = _latch.of(day);
    final alarmAt = alarmOn(await alarms.today(), today);
    final early = MorningFacts(now: now, alarmAt: alarmAt, ring: ring);
    final free = await daysOff.isFree(today);
    final sick = await daysOff.isSick(today, pull: pull && early.needsPhone);
    final isAsked = early.needsPhone && !free && !sick;
    final published = isAsked ? planted ?? await alarms.phone.fetch() : null;
    final logs = published == null
        ? const <PhoneLog>[]
        : phoneLogsOf(published, home.log);
    final view = PhoneView.of(logs);
    return (
      facts: MorningFacts(
        now: now,
        alarmAt: alarmAt,
        freeDay: free,
        sickDay: sick,
        away: view.awayOn(day),
        sessionStarted: newestSession(logs)?.date == day,
        phoneRang: view.ringDay == day,
        ring: ring,
        settled: _settledOn(day, ring),
        bypassAt: view.bypassOn(day),
      ),
      reachable: !isAsked || published != null,
    );
  }

  /// One run of the timer in the morning.
  Future<Decision> tick(DateTime now) async {
    final (:facts, :reachable) = await _look(now);
    final day = '${Day.of(now)}';
    final alarm = localIso(facts.alarmAt);
    // Before a ring: the check needs the monitors for itself.
    await maybeProbe(
      home,
      desk.loop.commands,
      uid: desk.loop.uid,
      now: now,
      alarmAt: facts.alarmAt,
    );
    final decision = facts.decide();
    final (ring: rings, :reason) = decision;
    _memory.logChange(
      'fallback_tick',
      '$day|${rings ? 'True' : 'False'}|$reason',
      '${rings ? 'ring' : 'quiet'}: $reason',
      {'ring': rings, 'reason': reason, 'alarm': alarm, 'reachable': reachable},
    );
    _settle(day, reason);
    final ring = facts.ring;
    if (rings && reason == bypass) {
      final at = facts.bypassAt!;
      await desk.ring(
        _event,
        reason,
        () => _pollBypass(at),
        now: now,
        fields: {'bypass_at': localIso(at), 'alarm': alarm},
      );
    } else if (rings) {
      await desk.ring(
        _event,
        reason,
        () => _poll(day),
        now: now,
        fields: {'alarm': alarm},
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
    final (:facts, :reachable) = await look(now, pull: false, planted: planted);
    return '${verdictLine(now, facts.decide())}\n'
        '  alarm A=${clockText(facts.alarmAt)} free_day=${facts.freeDay} '
        'sick_day=${facts.sickDay} away=${facts.away} '
        'firebase=${reachable ? 'ok' : 'UNREACHABLE'}\n'
        '  session_started=${facts.sessionStarted} '
        'ring_started=${facts.phoneRang} settled=${facts.settled} '
        'bypass_at=${facts.bypassAt}\n'
        '  latch=${facts.ring}';
  }

  /// What this PC knows about today. It does not ask the phone for its state.
  Future<String> show(DateTime now) async {
    final today = Day.of(now);
    final ring = _latch.of('$today');
    final alarmAt = alarmOn(await alarms.today(), today);
    return 'today $today: A=${clockText(alarmAt)} '
        'free_day=${await daysOff.isFree(today)} '
        'sick_day=${await daysOff.isSick(today)}\n'
        '  latch=$ring\n'
        '  last fallback_tick=${_memory.last('fallback_tick')}\n'
        '  settled=${_settledOn('$today', ring)}';
  }

  Future<Look> _look(DateTime now) async {
    final seen = await look(now, pull: true);
    if (seen.reachable) {
      _memory.keep('firebase_unreachable', null);
    } else {
      _memory.logChange(
        'firebase_unreachable',
        '${Day.of(now)}',
        'treating as no ping, no session',
        {'alarm': localIso(seen.facts.alarmAt)},
      );
    }
    return seen;
  }

  Future<String?> _poll(String day) async {
    final reason = (await _look(home.now())).facts.stopReason;
    if (reason != null) _settle(day, reason);
    return reason;
  }

  /// Without the network the bypass still counts, so it rings on.
  Future<String?> _pollBypass(DateTime bypassAt) async {
    final (:facts, :reachable) = await _look(home.now());
    if (reachable) return facts.bypassStopReason;
    return MorningFacts(
      now: facts.now,
      alarmAt: facts.alarmAt,
      bypassAt: bypassAt,
    ).bypassStopReason;
  }

  void _settle(String day, String reason) {
    if (isFinal(reason)) _memory.keep(_settled, '$day|$reason');
  }

  String? _settledOn(String day, RingRecord? ring) {
    if (isFinal(ring?.stopReason)) return ring!.stopReason;
    final kept = _memory.last(_settled) ?? '';
    final reason = kept.startsWith('$day|')
        ? kept.substring(day.length + 1)
        : '';
    return reason.isEmpty ? null : reason;
  }
}
