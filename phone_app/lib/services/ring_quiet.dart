import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/services.dart';
import 'package:wake_alarm_sync/services/alarm_scheduler.dart';

/// Keeps the ring quiet while the user is visibly doing the dismiss.
///
/// Away from home only: with no tags to walk between, all the user can do is
/// walk and answer, and the ring climbing over both was pure punishment. Each
/// sign of life buys a few quiet seconds, decided natively
/// (`AlarmVolume.gainAt`), so stopping brings the noise back by itself.
class RingQuiet {
  /// Creates a reporter; [channel] is injectable so tests need no platform.
  RingQuiet({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(AlarmScheduler.channelName);

  final MethodChannel _channel;

  /// Whether signs of life are reported at all; set once away is known.
  bool enabled = false;

  int _steps = 0;

  /// Reports a step count; only a higher one than before is a sign of life.
  void onSteps(int steps) {
    if (steps <= _steps) return;
    _steps = steps;
    onAnswering();
  }

  /// Reports that the answer field was touched.
  void onAnswering() {
    if (enabled) unawaited(_note());
  }

  /// Never throws: a ring that stays loud is a nuisance, a crashed dismiss
  /// screen is an alarm with no way out.
  Future<void> _note() async {
    try {
      await _channel.invokeMethod<void>('noteActivity');
    } on PlatformException catch (e) {
      developer.log('noteActivity failed: $e', name: 'WakeAlarmRing');
    } on MissingPluginException catch (e) {
      developer.log('noteActivity missing: $e', name: 'WakeAlarmRing');
    }
  }
}
