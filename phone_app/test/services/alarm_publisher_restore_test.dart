import 'dart:convert';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wake_alarm_sync/services/alarm_publisher.dart';
import 'package:wake_alarm_sync/services/alarm_sync_service.dart';
import 'package:wake_alarm_sync/services/ramp_progress.dart';
import 'package:wake_alarm_sync/services/settings_sync.dart';

import '../e2e_support.dart';
import '../fake_day_pool_store.dart';
import '../fake_secure_storage.dart';

Future<AlarmSyncService> _service({
  LogPersistence? persistence,
  String deviceId = 'test-device',
}) => AlarmSyncService.open(
  persistence: persistence ?? MemPersistence(),
  deviceId: deviceId,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a reinstall restores the ramp before its first publish', () async {
    installE2eTestStorage();
    SharedPreferences.setMockInitialValues({
      'github_token': 'ghp_configured',
      RampProgress.kEarnedKey: jsonEncode(['2026-11-01']),
    });

    final github = MemGitHub();
    final a = await _service(deviceId: 'a');
    await stageLocalSettings(a);
    await a.setLocal(5, 30);
    await a.push('ghp_configured', httpClient: github.httpClient);

    SharedPreferences.setMockInitialValues(<String, Object>{
      'github_token': 'ghp_configured',
    });
    final b = await _service(deviceId: 'b');
    final restored = await AlarmPublisher().restoreBeforeFirstPublish(
      b,
      httpClient: github.httpClient,
    );

    expect(restored, isTrue);
    expect(await RampProgress.load(), contains('2026-11-01'));
    expect(b.currentAlarm, (hour: 5, minute: 30));
  });

  test('an install that already published does not pull first', () async {
    installE2eTestStorage();
    installFakeSecureStorage();
    SharedPreferences.setMockInitialValues(<String, Object>{
      'github_token': 'ghp_configured',
    });

    final service = await _service();
    await service.setLocal(7, 0);

    final pulled = await AlarmPublisher().restoreBeforeFirstPublish(service);

    expect(pulled, isFalse);
  });

  test('an unconfigured install does not pull', () async {
    installE2eTestStorage();
    installFakeSecureStorage();
    SharedPreferences.setMockInitialValues(<String, Object>{});

    final service = await _service();

    final pulled = await AlarmPublisher().restoreBeforeFirstPublish(service);

    expect(pulled, isFalse);
  });
}
