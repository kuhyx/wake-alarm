/// What all devices together say about the ring.
///
/// What holds now (the ring screen, the penalty) is taken from the newest
/// stamp. The events are history, so they are joined: a phone that was set up
/// again starts with an empty list, and must not erase the old one.
library;

import 'package:python_compat/python_compat.dart';
import 'package:wake_alarm_pc/src/phone/phone_events.dart';
import 'package:wake_alarm_pc/src/phone/phone_log.dart';

/// The joined facts.
class PhoneView {
  /// Creates it.
  const new({this.ringDay, this.stick, this.events = const [], this.lastPush});

  /// Joins [logs].
  factory of(List<PhoneLog> logs) => PhoneView(
    ringDay: newestField(logs, 'ring_started', ringDayOf),
    stick: newestField(logs, 'stick_state', stickStateOf),
    events: _joined(logs),
    lastPush: _lastPush(logs),
  );

  /// The day on which the ring screen of the phone last opened.
  final String? ringDay;

  /// The penalty of the phone.
  final StickState? stick;

  /// All events of all devices, each once.
  final List<PhoneEvent> events;

  /// When a phone last wrote anything, in seconds since 1970.
  final double? lastPush;

  Iterable<PhoneEvent> _of(String kind) => events.where((e) => e.kind == kind);

  /// When he got round the ring of [day] last, unless he did the full dismiss
  /// after it. An event with `ring` false is a ring that a restart cut off:
  /// the PC does not ring for that.
  DateTime? bypassOn(String day) {
    final newest = _of('bypass')
        .where((e) => e.data['date'] == day && e.data['ring'] != false)
        .map((e) => e.instant)
        .nonNulls
        .fold<DateTime?>(null, _later);
    if (newest == null) return null;
    final dismissed = _of('dismissed')
        .any((e) => e.instant?.isAfter(newest) ?? false);
    return dismissed ? null : newest;
  }

  /// Whether the phone rang on [day] and measured that it is not at home.
  bool awayOn(String day) => _of('away').any((e) => e.data['date'] == day);

  /// When he first got up on [day], if that was away from home.
  DateTime? upAwayAt(String day) => !awayOn(day)
      ? null
      : _of('dismissed')
            .map((e) => e.instant)
            .nonNulls
            .where((at) => '${Day.of(at)}' == day)
            .fold<DateTime?>(
              null,
              (first, at) => first == null || at.isBefore(first) ? at : first,
            );

  /// Since when the notifications are off, if the last event of [day] about
  /// them says so. One that does not say on or off is skipped: it may neither
  /// start the ring of 21:00 nor stop it.
  DateTime? notificationsOffSince(String day) {
    (DateTime, bool)? newest;
    for (final event in _of('notifications')) {
      final on = event.data['enabled'];
      final at = event.instant;
      if (on is! bool || at == null || '${Day.of(at)}' != day) continue;
      if (newest == null ||
          at.isAfter(newest.$1) ||
          (at == newest.$1 && on && !newest.$2)) {
        newest = (at, on);
      }
    }
    return newest == null || newest.$2 ? null : newest.$1;
  }
}

DateTime _later(DateTime? one, DateTime other) =>
    one == null || other.isAfter(one) ? other : one;

List<PhoneEvent> _joined(List<PhoneLog> logs) {
  const field = 'phone_events';
  // The newest log first; the order of the list where stamps are the same.
  final order = [for (final (at, log) in logs.indexed) (log.stamp(field), at)]
    ..sort(
      (a, b) => switch (b.$1.compareTo(a.$1)) {
        0 => a.$2.compareTo(b.$2),
        final order => order,
      },
    );
  final seen = <String>{};
  return [
    for (final (_, at) in order)
      if (logs[at].value(field) case final List<Object?> list)
        for (final event in list.map(PhoneEvent.of).nonNulls)
          if (seen.add(event.identity)) event,
  ];
}

double? _lastPush(List<PhoneLog> logs) => logs
    .where((log) => log.device != focusOwnerDevice)
    .expand((log) => log.names.map(log.stamp))
    .map(secondsOfStamp)
    .nonNulls
    .fold(null, (last, at) => last == null || at > last ? at : last);
