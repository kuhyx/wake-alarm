import 'dart:developer' as developer;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:wake_alarm_sync/services/alarm_sync_service.dart';
import 'package:wake_alarm_sync/services/enforcement_bridge.dart';
import 'package:wake_alarm_sync/services/enforcement_sync.dart';
import 'package:wake_alarm_sync/services/firebase_backend.dart';
import 'package:wake_alarm_sync/services/ring_started_store.dart';
import 'package:wake_alarm_sync/services/session_rules.dart';
import 'package:wake_alarm_sync/services/sync_settings.dart';

/// Tells the PC the phone is ringing.
///
/// The PC's fallback alarm rings when no `ring_started` for today has
/// arrived by A + 2 min, so this publishes straight away instead of waiting
/// for the next sync. Two sources run it: the headless engine the alarm
/// starts natively (`HeadlessRingStart.kt`, [source] `alarm`) and the ring
/// screen (`ring_screen`) -- the screen does not always open. The first
/// ring of the day wins, and once it has reached the backend the other
/// source does not push again. It never throws and nothing waits on it: a
/// slow or broken network must never stand between the user and the
/// dismiss sequence.
class RingStartRecorder {
  /// Creates a recorder; every dependency is injectable for tests.
  RingStartRecorder({
    EnforcementBridge? bridge,
    Future<AlarmSyncService> Function()? open,
    Future<void> Function(AlarmSyncService service, String token)? push,
    DateTime Function()? now,
    this.openedEvent = 'ring_screen_opened',
    this.source = 'ring_screen',
  }) : _bridge = bridge ?? EnforcementBridge(),
       _open = open ?? AlarmSyncService.open,
       _push = push ?? ((service, token) => service.push(token)),
       _now = now ?? DateTime.now;

  final EnforcementBridge _bridge;
  final Future<AlarmSyncService> Function() _open;
  final Future<void> Function(AlarmSyncService, String) _push;
  final DateTime Function() _now;

  /// Event logged before anything else, or null for none (headless).
  final String? openedEvent;

  /// Which source published, in `ring_started_published`'s data.
  final String source;

  /// The newest push, maybe still running: the next one waits for it, because
  /// two at once each send their own copy of the log and the older can win.
  Future<bool>? _pushing;

  /// Logs the open, records today's start, and publishes it. Never throws.
  ///
  /// Returns whether the publish reached the backend, for tests.
  Future<bool> record() => _pushing = _record();

  /// Tells the PC nobody is at home today, so it does not ring an empty flat
  /// (`_fallback_policy.py`, `away`). Never throws.
  ///
  /// [detail] says how the phone knows; call it for a measured away only, and
  /// again when more is known. It is logged at once, so any later push carries
  /// it even when the one in progress hangs.
  /// Returns whether the publish reached the backend, for tests.
  Future<bool> away(String detail) => _pushing = _away(detail, _pushing);

  Future<bool> _away(String detail, Future<bool>? earlier) async {
    try {
      await _bridge.appendEvent('away', <String, Object?>{
        'date': SessionRules.dateKey(_now()),
        'detail': detail,
      });
      await earlier;
      return await _publish('away');
    } on Object catch (e) {
      _log('away not published: $e');
      return false;
    }
  }

  Future<bool> _record() async {
    final opened = openedEvent;
    if (opened != null) {
      try {
        await _bridge.appendEvent(opened);
      } on Object catch (e) {
        _log('$opened not logged: $e');
      }
    }
    try {
      final entry = await RingStartedStore.recordFirst(_now());
      if (await RingStartedStore.publishedOn(entry['date'])) return true;
      if (!await _publish('ring_started')) return false;
      final date = '${entry['date']}';
      await RingStartedStore.markPublished(date);
      await _bridge.appendEvent('ring_started_published', <String, Object?>{
        'date': date,
        'source': source,
      });
      return true;
    } on Object catch (e) {
      _log('ring_started not published: $e');
      return false;
    }
  }

  /// Pushes the enforcement fields; false when no backend is set up.
  Future<bool> _publish(String what) async {
    final settings = await SyncSettings.load();
    final hasFirebase = await loadAccount() != null;
    if (!settings.isConfigured && !hasFirebase) {
      _log('$what not published: no sync backend');
      return false;
    }
    final service = await _open();
    // Only the enforcement fields: the ring is no time to restage tags
    // and history, and the push carries the whole log regardless.
    await stageEnforcementData(service, bridge: _bridge, now: _now);
    await _push(service, settings.token);
    return true;
  }

  // developer.log is invisible in a release build; logcat needs debugPrint.
  void _log(String message) {
    debugPrint('WakeAlarmRing: $message');
    developer.log(message, name: 'WakeAlarmRing');
  }
}
