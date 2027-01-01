/// When the PC rings in the morning. Nothing here reads a file or a clock.
///
/// A bypass (he got round the ring of the phone) rings first of all: for 30
/// minutes, whatever else happened today. Else it rings from 5 minutes before
/// the alarm to 45 minutes after it, when the phone did not ring within 2
/// minutes, or when no morning began within 15. A ring that began goes on
/// after that time too, as the PC may have slept. It stops when the morning
/// begins or after 30 minutes, and then it is silent for the day.
library;

import 'package:wake_alarm_pc/src/fallback/ring_latch.dart';

/// To ring or not, and why in one word.
typedef Decision = ({bool ring, String reason});

/// Why it rings: he got round the ring of the phone.
const String bypass = 'bypass';

const _away = 'away';
const _started = 'session_started';

const _before = Duration(minutes: 5);
const _after = Duration(minutes: 45);

/// How long after the alarm the phone may be silent.
const phoneSilent = Duration(minutes: 2);

const _noSession = Duration(minutes: 15);

// How long after the alarm the phone is asked for a bypass.
const _bypassWatch = Duration(hours: 4);

/// Whether [reason] holds for the whole day. Without the network the PC rings,
/// but not for one who was seen awake already.
bool isFinal(String? reason) =>
    reason == _away || reason == _started || reason == cap;

/// What one decision needs.
class MorningFacts {
  /// Creates it.
  const new({
    required this.now,
    required this.alarmAt,
    this.freeDay = false,
    this.sickDay = false,
    this.away = false,
    this.sessionStarted = false,
    this.phoneRang = false,
    this.ring,
    this.settled,
    this.bypassAt,
  });

  /// The time now.
  final DateTime now;

  /// The alarm of today.
  final DateTime alarmAt;

  /// Whether today is a free day.
  final bool freeDay;

  /// Whether today is a sick day without the alarm.
  final bool sickDay;

  /// Whether the phone rang today and is not at home.
  final bool away;

  /// Whether a morning began today.
  final bool sessionStarted;

  /// Whether the phone opened its ring screen today.
  final bool phoneRang;

  /// The ring of today, if the PC rang.
  final RingRecord? ring;

  /// A reason for the whole day that was seen before.
  final String? settled;

  /// The bypass that still counts.
  final DateTime? bypassAt;

  /// Whether the phone must be asked. Else the answer is known already.
  bool get needsPhone => _inWindow || _isWithin(_bypassWatch);

  bool get _inWindow => ring?.started != null || _isWithin(_after);

  bool _isWithin(Duration after) =>
      !now.isBefore(alarmAt.subtract(_before)) &&
      now.isBefore(alarmAt.add(after));

  bool _isPast(Duration after) => !now.isBefore(alarmAt.add(after));

  String? get _dayOff => freeDay
      ? 'free_day'
      : sickDay
      ? 'sick_day'
      : away
      ? _away
      : null;

  /// Why a ring must stop; null to go on. That the phone wakes up is no
  /// reason: that he gets up is.
  String? get stopReason =>
      _dayOff ??
      (isFinal(settled) ? settled : null) ??
      (sessionStarted ? _started : null) ??
      ((ring?.isCapped(now) ?? false) ? cap : null);

  /// The same for the ring of a bypass, which has 30 minutes of its own.
  String? get bypassStopReason {
    final off = _dayOff;
    final at = bypassAt;
    if (off != null) return off;
    if (at == null) return 'bypass_cleared';
    return now.isBefore(at.add(ringCap)) ? null : cap;
  }

  /// To ring or not.
  Decision decide() {
    final off = _dayOff;
    if (off != null) return (ring: false, reason: off);
    if (bypassStopReason == null) return (ring: true, reason: bypass);
    if (!_inWindow) return (ring: false, reason: 'outside_window');
    final stop = stopReason;
    if (stop != null) return (ring: false, reason: stop);
    if (!phoneRang && _isPast(phoneSilent)) {
      return (ring: true, reason: 'phone_silent');
    }
    if (_isPast(_noSession)) return (ring: true, reason: 'no_session');
    return (ring: false, reason: 'waiting');
  }
}
