import 'package:http/http.dart' as http;
import 'package:wake_alarm_sync/services/alarm_arming.dart';
import 'package:wake_alarm_sync/services/alarm_policy.dart';
import 'package:wake_alarm_sync/services/alarm_scheduler.dart';
import 'package:wake_alarm_sync/services/alarm_sync_service.dart';
import 'package:wake_alarm_sync/services/firebase_backend.dart';
import 'package:wake_alarm_sync/services/settings_sync.dart';
import 'package:wake_alarm_sync/services/sync_settings.dart';
import 'package:wake_alarm_sync/site_app.dart';

/// What a publish did: the status line, and the time it armed and published.
///
/// The time can differ from the one asked for: a reinstall's first pull
/// restores the earned ramp (and a pending early alarm), so the screen must
/// re-arm and redraw when it does.
typedef PublishResult = ({String status, int hour, int minute});

/// Publishes the armed alarm to the PC and arms the phone's own alarm.
///
/// Split out of `home_screen.dart` for the 250-line gate, and because none of
/// this is UI: it returns a message for the screen to render rather than
/// calling `setState` itself, which also makes it testable without a widget.
///
/// Offline-first: the local half — storing the time and arming the phone —
/// always runs. The sync half degrades to a status line, and the next
/// publish (app start, settings return, an earlier tap) retries it.
///
/// One exception, a fresh install that has never pulled
/// ([AlarmSyncService.hasPulledOnce]): its ramp is empty, so the time it
/// would store is the default, and a fresh HLC on it would beat the previous
/// install's earned time on the PC. It arms the phone but stores no alarm
/// fields until one pull has restored the ramp; see [_firstPublish].
class AlarmPublisher {
  /// Creates a publisher; [arming] and [resolvePolicy] are injectable for
  /// tests.
  AlarmPublisher({
    AlarmArming? arming,
    Future<AlarmPolicy> Function()? resolvePolicy,
  }) : arming = arming ?? AlarmArming(AlarmScheduler()),
       _resolvePolicy = resolvePolicy ?? AlarmPolicy.load;

  /// Bridge that arms the phone's own alarm.
  final AlarmArming arming;

  final Future<AlarmPolicy> Function() _resolvePolicy;

  /// Publishes [hour]:[minute] and arms the alarm, returning a status line.
  ///
  /// Never throws: this runs unattended from the app's init seam, so a sync
  /// failure must degrade to a message rather than take the screen down.
  Future<PublishResult> publish({
    required AlarmSyncService? service,
    required int hour,
    required int minute,
    http.Client? httpClient,
  }) async {
    if (!siteApp && service != null && !await service.hasPulledOnce()) {
      return await _firstPublish(service, hour, minute, httpClient);
    }
    final status = await _publish(service, hour, minute, httpClient);
    return (status: status, hour: hour, minute: minute);
  }

  Future<String> _publish(
    AlarmSyncService? service,
    int hour,
    int minute,
    http.Client? httpClient,
  ) async {
    // The local half first: store the time (when a store exists) and arm the
    // phone. Neither depends on a backend or the network, so the alarm is set
    // even on a plane — the sync status below is the only thing that cannot
    // complete offline.
    Exception? saveError;
    if (service != null) {
      try {
        await service.setLocal(hour, minute);
      } on Exception catch (e) {
        // The log could not be written, so the PC must not be told
        // "synced": pushing now would publish the previous time.
        saveError = e;
      }
    }
    final (armProblem, inClock) = await _arm(hour, minute);

    if (saveError != null) {
      return armProblem ?? '${armedFor(hour, minute)}Error: $saveError';
    }

    // The sync half: stage the settings that ride on the record, push, take
    // the winners back into prefs (how a fresh install gets its tags).
    // The public browser build has no PC to sync to.
    if (siteApp) return armProblem ?? armedFor(hour, minute);

    if (service != null) {
      final settings = await SyncSettings.load();
      if (await _configured(settings)) {
        try {
          await _sync(service, settings, httpClient);
        } on Exception catch (e) {
          // The local save and the arming are already done; only the push
          // failed. Say so — the time is not lost, it rides the next publish.
          return armProblem ??
              '${armedFor(hour, minute)}Saved locally — will sync to PC. '
                  'Error: $e';
        }
      } else {
        return armProblem ?? _connectFirst(hour, minute);
      }
    } else {
      // Distinct from the "connect a backend" line on purpose. Both used to
      // report the same thing, so a store that failed to open looked like a
      // configuration the user had never done.
      return armProblem ??
          '${armedFor(hour, minute)}Sync store unavailable — reopen the app.';
    }
    return armProblem ?? syncedStatus(hour, minute, inClock: inClock);
  }

  /// The first publish of an install that has never pulled.
  ///
  /// Arms the phone at [hour]:[minute] (offline-first still holds) but does
  /// not store it. Pushes without alarm fields — the merge carries the
  /// previous install's time back out at its own, older HLC, so the PC keeps
  /// reading it — then applies the restored ramp and override, re-resolves
  /// the policy, and only then stores, arms and pushes that time. A failed
  /// pull (offline, passphrase not entered, backend error) stores nothing
  /// and says so; the next publish retries.
  Future<PublishResult> _firstPublish(
    AlarmSyncService service,
    int hour,
    int minute,
    http.Client? httpClient,
  ) async {
    // No Clock handoff here: the default time is about to be replaced, and a
    // failed pull would leave the Clock app ringing at it.
    final (armProblem, _) = await _arm(hour, minute, clock: false);
    PublishResult held(String why) =>
        (status: armProblem ?? why, hour: hour, minute: minute);
    final settings = await SyncSettings.load();
    if (!await _configured(settings)) return held(_connectFirst(hour, minute));
    try {
      await _sync(service, settings, httpClient);
      await service.markPulled();
    } on Exception catch (e) {
      return held('${armedFor(hour, minute)}Waiting for first sync — $e');
    }
    final AlarmPolicy policy;
    try {
      policy = await _resolvePolicy();
    } on Exception catch (e) {
      return held('${armedFor(hour, minute)}Error: $e');
    }
    final status = await _publish(
      service,
      policy.hour,
      policy.minute,
      httpClient,
    );
    return (status: status, hour: policy.hour, minute: policy.minute);
  }

  /// Arms the phone and, when [clock], hands the time to the Clock app.
  ///
  /// Returns the problem that kept it from arming (null when armed) and
  /// whether the Clock handoff completed.
  Future<(String?, bool)> _arm(
    int hour,
    int minute, {
    bool clock = true,
  }) async {
    String? armProblem;
    var inClock = false;
    try {
      armProblem = await arming.arm(hour, minute);
      if (armProblem == null && clock && !siteApp) {
        inClock = await arming.registerWithClockApp(hour, minute);
      }
    } on Exception catch (e) {
      armProblem ??= 'Error: $e';
    }
    return (armProblem, inClock);
  }

  /// syncBackend() falls back to GitHub alone, or pushes to Firebase alone
  /// via the mirror, so either credential is enough to proceed.
  Future<bool> _configured(SyncSettings settings) async =>
      settings.isConfigured || await loadAccount() != null;

  /// Stage the settings that ride on the record, push, take the winners
  /// back into prefs.
  Future<void> _sync(
    AlarmSyncService service,
    SyncSettings settings,
    http.Client? httpClient,
  ) async {
    await stageLocalSettings(service);
    await service.push(settings.token, httpClient: httpClient);
    await applySyncedSettings(service);
  }
}

String _connectFirst(int hour, int minute) =>
    '${armedFor(hour, minute)}Connect a sync backend in Settings first.';

/// The "Armed for HH:MM." prefix every status line shares: the local arm is
/// what succeeded, whatever the sync half reports.
String armedFor(int hour, int minute) =>
    'Armed for '
    '${hour.toString().padLeft(2, '0')}:'
    '${minute.toString().padLeft(2, '0')}. ';

/// The success line, naming the armed time; names the Clock app only when
/// the handoff to it completed before its timeout, so a silent timeout
/// never claims it.
String syncedStatus(int hour, int minute, {required bool inClock}) {
  final synced = '${armedFor(hour, minute)}Synced to PC ✓';
  return inClock ? '$synced Clock app set ✓' : synced;
}
