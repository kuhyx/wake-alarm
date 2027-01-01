/// One ring from its first event to its last, for the morning and the evening.
library;

import 'package:wake_alarm_pc/src/base/wake_home.dart';
import 'package:wake_alarm_pc/src/fallback/ring_latch.dart';
import 'package:wake_alarm_pc/src/ring/ring_loop.dart';
import 'package:wake_alarm_pc/src/ring/ring_wav.dart';

/// Rings, and writes down that it did.
class RingDesk {
  /// Creates it.
  const new(this.home, this.loop, this.sound);

  /// The clock and the log.
  final WakeHome home;

  /// What makes the noise.
  final RingLoop loop;

  /// The files of the sound.
  final RingSound Function() sound;

  /// Rings until [poll] gives a reason. The events are `NAME_start` and
  /// `NAME_stop`; with a [latch] the ring is kept there, and goes on from
  /// [before].
  Future<String> ring(
    String name,
    String reason,
    Future<String?> Function() poll, {
    required DateTime now,
    Map<String, Object?> fields = const {},
    RingLatch? latch,
    RingRecord? before,
  }) async {
    final record = latch?.begin(before, now, reason);
    home.log.event('${name}_start', reason, {
      'reason': reason,
      if (record != null) 'resumed': before?.startedAt != null,
      ...fields,
      if (record != null) 'started_at': record.startedAt,
    });
    var stopped = terminated;
    try {
      return stopped = await loop.ring(sound(), poll);
    } finally {
      // Also when the sound could not be made: no ring may stay open.
      if (record == null) {
        home.log.event('${name}_stop', stopped, {
          'stop_reason': stopped,
          'reason': reason,
        });
      } else {
        close(name, latch!, record, stopped);
      }
    }
  }

  /// Ends [record] in [latch] and logs it.
  void close(String name, RingLatch latch, RingRecord record, String why) {
    final ended = latch.end(record, why);
    home.log.event('${name}_stop', why, {
      'stop_reason': why,
      'started_at': ended.startedAt,
      'stopped_at': ended.stoppedAt,
    });
  }
}
