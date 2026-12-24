/// A reinstall's first publish must never send the default alarm time.
///
/// The old install's log sits on the backend with earned ramp dates and an
/// earned (earlier) time; the reinstalled phone starts with empty prefs and
/// no log. Before the gate, its first publish stamped the default ramp time
/// with a fresh HLC, which beat the earned time on the PC.
library;

import 'dart:convert';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wake_alarm_sync/services/alarm_arming.dart';
import 'package:wake_alarm_sync/services/alarm_policy.dart';
import 'package:wake_alarm_sync/services/alarm_publisher.dart';
import 'package:wake_alarm_sync/services/alarm_ramp.dart';
import 'package:wake_alarm_sync/services/alarm_scheduler.dart';
import 'package:wake_alarm_sync/services/alarm_sync_service.dart';
import 'package:wake_alarm_sync/services/override_sync.dart';
import 'package:wake_alarm_sync/services/settings_sync.dart';

import '../e2e_support.dart';
import '../fake_day_pool_store.dart';
import '../fake_secure_storage.dart';

const _oldId = 'old-install';
const _newId = 'new-install';
const _path = 'wake-alarm-sync/devices-e2e/$_newId/alarm.json';

class _Scheduler extends AlarmScheduler {
  _Scheduler() : super(channel: const MethodChannel('test/alarm'));

  final List<String> calls = [];

  @override
  Future<bool> canUseFullScreenIntent() async => true;

  @override
  Future<void> schedule(int hour, int minute) async =>
      calls.add('$hour:$minute');
}

class _Arming extends AlarmArming {
  _Arming(super.scheduler);

  final List<String> clock = [];

  @override
  Future<bool> registerWithClockApp(int hour, int minute) async {
    clock.add('$hour:$minute');
    return true;
  }
}

class _Offline extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      throw http.ClientException('offline');
}

final _today = DateTime.now();
final _evening = DateTime(_today.year, _today.month, _today.day, 22);
final _fireDay = DateTime(_today.year, _today.month, _today.day + 1);

/// Every day from 60 to 31 days back: enough earned non-workdays to move
/// the ramp well off its default.
final Set<String> _earned = {
  for (var i = 31; i <= 60; i++)
    rampDateKey(DateTime(_today.year, _today.month, _today.day - i)),
};
final int _rampTime = rampMinutesOn(_fireDay, _earned);
final int _defaultTime = rampMinutesOn(_fireDay, const <String>{});

String _hm(int minutes) => '${minutes ~/ 60}:${minutes % 60}';

/// Pushes the old install's record, then wipes prefs like an uninstall.
Future<MemGitHub> _oldInstall({Map<String, Object?>? override}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final remote = MemGitHub();
  final old = await AlarmSyncService.open(
    persistence: MemPersistence(),
    deviceId: _oldId,
  );
  final hlc = Hlc.newTick(
    _oldId,
    wallTimeMsOverride: DateTime.now().millisecondsSinceEpoch - 3600000,
  );
  await old.setFields({
    'alarm_hour': _rampTime ~/ 60,
    'alarm_minute': _rampTime % 60,
    rampEarnedField: _earned.toList()..sort(),
    earlyOverrideField: ?override,
  }, hlc);
  await old.pushWith(remote.client());
  SharedPreferences.setMockInitialValues(<String, Object>{
    'github_token': 'ghp_configured',
  });
  return remote;
}

/// The alarm time in this install's pushed log, as the PC would read it.
Future<String?> _pushedTime(MemGitHub remote) async {
  final text = await remote.opened(_path);
  if (text == null) return null;
  final fields = ((jsonDecode(text) as Map)['alarm'] as Map)['fields'] as Map;
  final hour = fields['alarm_hour'] as List?;
  final minute = fields['alarm_minute'] as List?;
  if (hour == null || minute == null) return null;
  return '${hour.first}:${minute.first}';
}

Future<AlarmSyncService> _fresh() =>
    AlarmSyncService.open(persistence: MemPersistence(), deviceId: _newId);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(installE2eTestStorage);

  test('the setup really has an earned time off the default', () {
    expect(_rampTime, lessThan(_defaultTime));
  });

  test(
    'a reinstall restores the earned time and never pushes the default',
    () async {
      final remote = await _oldInstall();
      final service = await _fresh();
      final scheduler = _Scheduler();
      final arming = _Arming(scheduler);
      String? betweenPushes;
      final result =
          await AlarmPublisher(
            arming: arming,
            resolvePolicy: () async {
              // Between the two pushes: the first one must have carried the old
              // install's time through, not this install's default.
              betweenPushes = await _pushedTime(remote);
              return await AlarmPolicy.load(now: _evening);
            },
          ).publish(
            service: service,
            hour: _defaultTime ~/ 60,
            minute: _defaultTime % 60,
            httpClient: remote.httpClient,
          );

      expect(betweenPushes, _hm(_rampTime));
      expect(await _pushedTime(remote), _hm(_rampTime));
      expect((result.hour, result.minute), (_rampTime ~/ 60, _rampTime % 60));
      expect(result.status, contains('Synced to PC ✓'));
      expect(await service.hasPulledOnce(), isTrue);
      // Armed locally at the default while held, then at the restored time;
      // only the restored time went to the Clock app.
      expect(scheduler.calls, [_hm(_defaultTime), _hm(_rampTime)]);
      expect(arming.clock, [_hm(_rampTime)]);
    },
  );

  for (final (why, storage) in [
    ('offline', () => _Offline() as http.Client?),
    ('locked', () => null),
  ]) {
    test('a failed first pull ($why) holds the alarm fields back', () async {
      final remote = await _oldInstall();
      if (why == 'locked') installFakeSecureStorage();
      final service = await _fresh();
      final putsBefore = remote.putPaths.length;
      final result =
          await AlarmPublisher(
            arming: _Arming(_Scheduler()),
            resolvePolicy: () => fail('nothing to resolve without a pull'),
          ).publish(
            service: service,
            hour: _defaultTime ~/ 60,
            minute: _defaultTime % 60,
            httpClient: storage() ?? remote.httpClient,
          );

      expect(result.status, contains('Waiting for first sync'));
      expect(result.status, contains('Armed for'));
      expect(service.currentAlarm, isNull);
      expect(await service.hasPulledOnce(), isFalse);
      expect(remote.putPaths.length, putsBefore);
      expect(await _pushedTime(remote), isNull);

      // Back online / unlocked: the next publish restores the earned time.
      installE2eTestStorage();
      SharedPreferences.setMockInitialValues(<String, Object>{
        'github_token': 'ghp_configured',
        AlarmSyncService.kFirstPullKey: false,
      });
      final retry =
          await AlarmPublisher(
            arming: _Arming(_Scheduler()),
            resolvePolicy: () => AlarmPolicy.load(now: _evening),
          ).publish(
            service: service,
            hour: _defaultTime ~/ 60,
            minute: _defaultTime % 60,
            httpClient: remote.httpClient,
          );
      expect(retry.status, contains('Synced to PC ✓'));
      expect(await _pushedTime(remote), _hm(_rampTime));
    });
  }

  test('a pending early alarm comes back with the restore', () async {
    final early = _rampTime - 45;
    final remote = await _oldInstall(
      override: {'minutes': early, 'fire_date': rampDateKey(_fireDay)},
    );
    final result =
        await AlarmPublisher(
          arming: _Arming(_Scheduler()),
          resolvePolicy: () => AlarmPolicy.load(now: _evening),
        ).publish(
          service: await _fresh(),
          hour: _defaultTime ~/ 60,
          minute: _defaultTime % 60,
          httpClient: remote.httpClient,
        );

    expect(_hm(result.hour * 60 + result.minute), _hm(early));
    expect(await _pushedTime(remote), _hm(early));
    final policy = await AlarmPolicy.load(now: _evening);
    expect(policy.isOverridden, isTrue);
    expect(policy.baselineHour * 60 + policy.baselineMinute, _rampTime);
  });

  test('an early alarm that already rang does not come back', () async {
    final remote = await _oldInstall(
      override: const {'minutes': null, 'fire_date': null},
    );
    final result =
        await AlarmPublisher(
          arming: _Arming(_Scheduler()),
          resolvePolicy: () => AlarmPolicy.load(now: _evening),
        ).publish(
          service: await _fresh(),
          hour: _defaultTime ~/ 60,
          minute: _defaultTime % 60,
          httpClient: remote.httpClient,
        );

    expect(_hm(result.hour * 60 + result.minute), _hm(_rampTime));
    expect(await _pushedTime(remote), _hm(_rampTime));
  });

  test('a brand-new account publishes the default once pulled', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'github_token': 'ghp_configured',
    });
    final remote = MemGitHub();
    final service = await _fresh();
    final result =
        await AlarmPublisher(
          arming: _Arming(_Scheduler()),
          resolvePolicy: () => AlarmPolicy.load(now: _evening),
        ).publish(
          service: service,
          hour: _defaultTime ~/ 60,
          minute: _defaultTime % 60,
          httpClient: remote.httpClient,
        );

    expect(result.status, contains('Synced to PC ✓'));
    expect(result.status, isNot(contains('Waiting')));
    expect(await _pushedTime(remote), _hm(_defaultTime));
    expect(await service.hasPulledOnce(), isTrue);
  });

  test('without a backend a fresh install stores no alarm fields', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final service = await _fresh();
    final result = await AlarmPublisher(arming: _Arming(_Scheduler()))
        .publish(service: service, hour: 7, minute: 57);

    expect(result.status, contains('Connect a sync backend'));
    // Stored, the default would later count as "already pulled" and be
    // pushed over the old install's time once a backend is connected.
    expect(service.currentAlarm, isNull);
    expect(await service.hasPulledOnce(), isFalse);
  });

  test('an install updated in place keeps the single-push path', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final persistence = MemPersistence();
    // Written by the previous app version, which had no first-pull flag.
    final before = await AlarmSyncService.open(
      persistence: persistence,
      deviceId: _newId,
    );
    await before.setLocal(7, 40);
    SharedPreferences.setMockInitialValues(<String, Object>{
      'github_token': 'ghp_configured',
    });
    final service = await AlarmSyncService.open(
      persistence: persistence,
      deviceId: _newId,
    );
    expect(await service.hasPulledOnce(), isTrue);

    final remote = MemGitHub();
    final result =
        await AlarmPublisher(
          arming: _Arming(_Scheduler()),
          resolvePolicy: () => fail('the old path does not re-resolve'),
        ).publish(
          service: service,
          hour: 7,
          minute: 39,
          httpClient: remote.httpClient,
        );
    expect(result.status, 'Armed for 07:39. Synced to PC ✓ Clock app set ✓');
    expect(await _pushedTime(remote), '7:39');
  });

  test(
    'another publisher pulling first does not count as the first pull',
    () async {
      final remote = await _oldInstall();
      final service = await _fresh();
      // The session/enforcement publishers push too, and their merge brings
      // the old alarm fields into this log before the alarm publisher runs.
      await service.pushWith(remote.client());
      expect(service.currentAlarm, isNotNull);
      expect(await service.hasPulledOnce(), isFalse);
    },
  );
}
