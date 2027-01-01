/// The record of the ring of one day: when it began, and why it ended.
///
/// A ring may last 30 minutes, counted from the first start here. So the limit
/// holds too when the PC slept or started again in between.
library;

import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:wake_alarm_pc/src/base/local_iso.dart';
import 'package:wake_alarm_pc/src/base/state_file.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';
import 'package:wake_alarm_pc/src/phone/phone_events.dart';

/// How long a ring may last.
const Duration ringCap = Duration(minutes: 30);

/// The reason of a ring that lasted that long.
const String cap = 'cap';

/// One ring.
class RingRecord {
  /// Creates it.
  const new(
    this.date, {
    this.startedAt,
    this.stoppedAt,
    this.reason,
    this.stopReason,
  });

  /// The day.
  final String date;

  /// When it first began.
  final String? startedAt;

  /// When it ended; null while it rings.
  final String? stoppedAt;

  /// Why it rings.
  final String? reason;

  /// Why it ended.
  final String? stopReason;

  /// When it first began.
  DateTime? get started => localInstant(startedAt);

  /// Whether it rang and nobody wrote down that it ended.
  bool get isOpen => startedAt != null && stoppedAt == null;

  /// Whether its 30 minutes are over at [now].
  bool isCapped(DateTime now) {
    if (stopReason == cap) return true;
    final end = started?.add(ringCap);
    return end != null && !now.isBefore(end);
  }

  @override
  String toString() =>
      '$date started=$startedAt stopped=$stoppedAt '
      'reason=$reason stop_reason=$stopReason';
}

/// Keeps the record in [file]. One that cannot be read is none, so it rings.
class RingLatch {
  /// Creates it.
  const new(this.home, this.file);

  /// The clock and the log.
  final WakeHome home;

  /// The file.
  final File file;

  StateFile get _state => StateFile(home, file, what: 'the record of the ring');

  /// The record of [day].
  RingRecord? of(String day) {
    final json = _state.read();
    if (json['date'] != day) return null;
    String? text(String name) => switch (json[name]) {
      final String text when text.isNotEmpty => text,
      _ => null,
    };
    return RingRecord(
      day,
      startedAt: text('started_at'),
      stoppedAt: text('stopped_at'),
      reason: text('reason'),
      stopReason: text('stop_reason'),
    );
  }

  /// Writes down that it rings; a ring that goes on keeps its first start.
  RingRecord begin(RingRecord? before, DateTime now, String reason) => _keep(
    RingRecord(
      '${Day.of(now)}',
      startedAt: before?.startedAt ?? localIso(now),
      reason: before?.startedAt == null ? reason : before!.reason,
    ),
  );

  /// Writes down that it ended.
  RingRecord end(RingRecord ring, String why) => _keep(
    RingRecord(
      ring.date,
      startedAt: ring.startedAt,
      stoppedAt: localIso(home.clock()),
      reason: ring.reason,
      stopReason: why,
    ),
  );

  RingRecord _keep(RingRecord ring) {
    _state.write({
      'date': ring.date,
      'started_at': ring.startedAt,
      'stopped_at': ring.stoppedAt,
      'reason': ring.reason,
      'stop_reason': ring.stopReason,
    });
    return ring;
  }
}
