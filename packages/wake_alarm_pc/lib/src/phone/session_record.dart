/// The morning session, as the phone described it.
///
/// The phone writes the sessions that ended into `morning_sessions` and the
/// live one into `current_session`. For one day a session that ended beats a
/// live one, whatever the stamps say: a phone that lost the network at the end
/// never cleared the live one.
library;

import 'package:wake_alarm_pc/src/phone/phone_log.dart';

/// The steps of the morning by the name that the phone uses, in their order.
/// `wake_alarm/tests/fixtures/session_legs.json` holds them for both sides.
const Map<String, String> sessionLegs = {
  'bathroomIn': 'Tap the bathroom tag',
  'showerDone': 'Shower, then tap the bathroom tag again',
  'dressed': 'Get dressed — tap the wardrobe tag',
  'atDesk': 'Sit down — tap the desk tag',
};

// The words of the phone, and those of the file that other programs read.
const Map<String, String> _outcomes = {
  'active': 'in_progress',
  'completed': 'completed',
  'failed': 'failed',
};

/// One morning.
class SessionRecord {
  /// Creates it.
  const new({
    required this.date,
    required this.outcome,
    required this.startedAt,
    required this.device,
    this.finishedAt,
    this.energy,
    this.weight,
    this.reRings = 0,
    this.publishedAt,
    this.passed = const {},
  });

  /// The day.
  final String date;

  /// `in_progress`, `completed` or `failed`.
  final String outcome;

  /// When it began, as the phone wrote it.
  final String startedAt;

  /// When it ended.
  final String? finishedAt;

  /// The energy, 1 to 5.
  final int? energy;

  /// The weight in kg.
  final double? weight;

  /// How often the phone rang again.
  final int reRings;

  /// The name of the device.
  final String device;

  /// When the phone published it, in seconds since 1970.
  final double? publishedAt;

  /// The names of the steps that are done.
  final Set<String> passed;

  /// Whether the morning is over.
  bool get finished => outcome != 'in_progress';

  /// The label of the first step that is not done; null when all are.
  String? get nextStep => sessionLegs.entries
      .where((leg) => !passed.contains(leg.key))
      .map((leg) => leg.value)
      .firstOrNull;

  /// Reads one session; null when its shape is wrong.
  static SessionRecord? of(
    Object? value, {
    required String device,
    required double? publishedAt,
  }) {
    if (value is! Map<String, Object?>) return null;
    final outcome = _outcomes[value['outcome']];
    final (date, started) = (value['date'], value['started_at']);
    if (date is! String || started is! String || outcome == null) return null;
    int? whole(String name) => switch (value[name]) {
      final int number => number,
      _ => null,
    };
    return SessionRecord(
      date: date,
      outcome: outcome,
      startedAt: started,
      finishedAt: switch (value['updated_at']) {
        final String updated when outcome != 'in_progress' => updated,
        _ => null,
      },
      energy: whole('energy'),
      weight: switch (value['weight_kg']) {
        final num kg => kg.toDouble(),
        _ => null,
      },
      reRings: whole('re_rings') ?? 0,
      device: device,
      publishedAt: publishedAt,
      passed: switch (value['passed']) {
        final Map<String, Object?> legs => {
          for (final MapEntry(:key, :value) in legs.entries)
            if (value case {'at': String()}) key,
        },
        _ => const {},
      },
    );
  }
}

/// The newest morning of all devices: by its day, then one that ended, then by
/// its stamp, then by the name of the device.
SessionRecord? newestSession(List<PhoneLog> logs) {
  (SessionRecord, String)? best;
  for (final log in logs) {
    for (final one in _sessionsOn(log)) {
      if (best == null || _compare(one, best) > 0) best = one;
    }
  }
  return best?.$1;
}

Iterable<(SessionRecord, String)> _sessionsOn(PhoneLog log) sync* {
  SessionRecord? read(Object? value, String stamp) => SessionRecord.of(
    value,
    device: log.device,
    publishedAt: secondsOfStamp(stamp),
  );
  final old = log.stamp('morning_sessions');
  if (log.value('morning_sessions') case final List<Object?> sessions) {
    for (final value in sessions) {
      final record = read(value, old);
      if (record != null && record.finished) yield (record, old);
    }
  }
  final now = log.stamp('current_session');
  final live = read(log.value('current_session'), now);
  if (live != null && !live.finished) yield (live, now);
}

int _compare((SessionRecord, String) a, (SessionRecord, String) b) {
  int phase(SessionRecord record) => record.finished ? 1 : 0;
  for (final order in [
    a.$1.date.compareTo(b.$1.date),
    phase(a.$1) - phase(b.$1),
    a.$2.compareTo(b.$2),
  ]) {
    if (order != 0) return order;
  }
  return a.$1.device.compareTo(b.$1.device);
}
