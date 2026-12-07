import 'dart:developer' as developer;

import 'package:crdt_sync/crdt_sync.dart';
import 'package:crdt_sync_flutter/crdt_sync_flutter.dart' show googleAnyIdToken;
import 'package:wake_alarm_sync/services/alarm_sync_e2e.dart';
import 'package:wake_alarm_sync/services/firebase_backend.dart';
import 'package:wake_alarm_sync/services/free_day_pool.dart';
import 'package:wake_alarm_sync/services/ramp_progress.dart';
import 'package:wake_alarm_sync/services/read_only_store.dart';
import 'package:wake_alarm_sync/services/session_store.dart';
import 'package:wake_alarm_sync/services/session_sync.dart';
import 'package:wake_alarm_sync/services/settings_sync.dart';
import 'package:wake_alarm_sync/services/sick_day_pool.dart';

/// The Desktop OAuth client id, baked in with `--dart-define`.
///
/// Never committed: CI passes the `DESKTOP_CLIENT_ID` secret and
/// `scripts/run-ramp-graph.sh` reads `~/.config/crdt-sync/desktop_client.json`
/// for a local build. Empty means "desktop sign-in not configured".
const String kDesktopClientId = String.fromEnvironment('DESKTOP_CLIENT_ID');

/// The Desktop OAuth client secret, baked in the same way.
const String kDesktopClientSecret = String.fromEnvironment(
  'DESKTOP_CLIENT_SECRET',
);

/// Where the desktop's read-only pull stands.
enum DesktopSyncStatus {
  /// Built without a Desktop client: no sign-in is possible.
  notConfigured,

  /// No Firebase session yet: show the sign-in button.
  signedOut,

  /// Signed in, but no (or a wrong) passphrase: nothing can be read.
  locked,

  /// The pull failed (network, plugin): show a retry.
  notSynced,

  /// The local copies are fresh from the remote.
  synced,
}

/// Pulls the ramp's data to the desktop, read-only.
///
/// Reads the earned dates and morning sessions off the encrypted alarm
/// record, and the free-day and sick-day pools, and merges them into the
/// same local stores the phone uses -- so the graph reads one code path on
/// both. Every remote is wrapped in [ReadOnlyStore]: nothing is published.
class DesktopPull {
  /// Creates a pull; the seams are for tests.
  DesktopPull({
    this.clientId = kDesktopClientId,
    Future<RemoteStore?> Function()? openClient,
    Future<RemoteStore> Function(RemoteStore)? openSealed,
    Future<FreeDayPool> Function()? openFree,
    Future<SickDayPool> Function()? openSick,
  }) : _openClient = openClient ?? openFirebase,
       _openSealed = openSealed ?? openAlarmStore,
       _openFree = openFree ?? FreeDayPool.open,
       _openSick = openSick ?? SickDayPool.open;

  /// The Desktop client id; empty means not configured.
  final String clientId;

  final Future<RemoteStore?> Function() _openClient;
  final Future<RemoteStore> Function(RemoteStore) _openSealed;
  final Future<FreeDayPool> Function() _openFree;
  final Future<SickDayPool> Function() _openSick;

  /// Runs one pull and reports where it stands. Never throws.
  Future<DesktopSyncStatus> pull() async {
    if (clientId.isEmpty) return DesktopSyncStatus.notConfigured;
    try {
      final client = await _openClient();
      if (client == null) return DesktopSyncStatus.signedOut;
      final readOnly = ReadOnlyStore(client);
      await _pullPools(readOnly);
      final RemoteStore sealed;
      try {
        sealed = await _openSealed(readOnly);
      } on SyncLockedException {
        return DesktopSyncStatus.locked;
      }
      final alarm = await pullMergedLog(
        sealed,
        prefix: alarmLayout.prefix,
        filename: 'alarm.json',
      );
      final fields = alarm['alarm']?.fields ?? const {};
      final earned = fields[rampEarnedField]?.$1;
      if (earned is List) {
        await RampProgress.merge(earned.whereType<String>());
      }
      final sessions = fields[sessionsField]?.$1;
      await SessionStore().mergeHistory(SessionStore.decodeSessions(sessions));
      return DesktopSyncStatus.synced;
    } on Object catch (e, stack) {
      developer.log(
        'desktop pull failed: $e',
        name: 'WakeAlarmSync',
        error: e,
        stackTrace: stack,
      );
      return DesktopSyncStatus.notSynced;
    }
  }

  /// Merges both day pools into the local copies. Free and sick days are
  /// plaintext Firebase logs (no E2E), so they need no passphrase.
  Future<void> _pullPools(RemoteStore client) async {
    final free = await _openFree();
    final freeLog = await pullMergedLog(
      client,
      prefix: FreeDayPool.pathPrefix,
      filename: FreeDayPool.filename,
    );
    await free.replaceAll(mergeLogs(free.snapshot(), freeLog));
    final sick = await _openSick();
    final sickLog = await pullMergedLog(
      client,
      prefix: SickDayPool.pathPrefix,
      filename: SickDayPool.filename,
    );
    await sick.replaceAll(mergeLogs(sick.snapshot(), sickLog));
  }

  /// Signs in to Firebase through the loopback browser flow.
  ///
  /// Returns whether a session now exists. Only reads afterwards.
  Future<bool> signIn() async {
    if (clientId.isEmpty) return false;
    try {
      final client = await openFirebaseWithGoogle(
        tokenFetcher: () => googleAnyIdToken(
          serverClientId: '',
          desktopClientId: clientId,
          // Empty only in an unconfigured build, which never gets here.
          // ignore: avoid_redundant_argument_values
          desktopClientSecret: kDesktopClientSecret,
        ),
      );
      return client != null;
    } on Object catch (e) {
      developer.log('desktop sign-in failed: $e', name: 'WakeAlarmSync');
      return false;
    }
  }
}
