import 'package:crdt_sync/crdt_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wake_alarm_sync/services/alarm_sync_e2e.dart';
import 'package:wake_alarm_sync/services/alarm_sync_service.dart';
import 'package:wake_alarm_sync/services/desktop_pull.dart';
import 'package:wake_alarm_sync/services/free_day_pool.dart';
import 'package:wake_alarm_sync/services/ramp_progress.dart';
import 'package:wake_alarm_sync/services/read_only_store.dart';
import 'package:wake_alarm_sync/services/settings_sync.dart';
import 'package:wake_alarm_sync/services/sick_day_pool.dart';

import '../fake_day_pool_store.dart';

Future<MemRemote> _remote() async {
  final remote = MemRemote();
  final phone = AlarmSyncService(
    LogStore(persistence: MemPersistence(), nodeId: 'phone-uuid'),
    deviceId: 'phone-uuid',
  );
  await phone.setFields({
    rampEarnedField: ['2026-10-02', '2026-10-03'],
  }, const Hlc(wallTimeMs: 1, counter: 0, nodeId: 'phone-uuid'));
  remote.files['${alarmLayout.prefix}/phone-uuid/alarm.json'] = logToJson(
    phone.snapshot(),
  );
  final free = FreeDayPool(
    LogStore(persistence: MemPersistence(), nodeId: 'phone-uuid'),
    deviceId: 'phone-uuid',
  );
  await free.mark(DateTime(2026, 12), now: DateTime(2026, 11, 10));
  remote.files['${FreeDayPool.pathPrefix}/phone-uuid/'
      '${FreeDayPool.filename}'] = logToJson(
    free.snapshot(),
  );
  return remote;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  DesktopPull pullOver(
    RemoteStore? remote, {
    String clientId = 'desktop-client',
    Future<RemoteStore> Function(RemoteStore)? sealed,
    FreeDayPool? free,
  }) => DesktopPull(
    clientId: clientId,
    openClient: () async => remote,
    openSealed: sealed ?? (s) async => s,
    openFree: () async =>
        free ??
        FreeDayPool(
          LogStore(persistence: MemPersistence(), nodeId: 'desk'),
          deviceId: 'desk',
        ),
    openSick: () async => SickDayPool(
      LogStore(persistence: MemPersistence(), nodeId: 'desk'),
      deviceId: 'desk',
    ),
  );

  test('no Desktop client compiled in: not configured', () async {
    expect(
      await pullOver(MemRemote(), clientId: '').pull(),
      DesktopSyncStatus.notConfigured,
    );
  });

  test('no Firebase session: signed out', () async {
    expect(await pullOver(null).pull(), DesktopSyncStatus.signedOut);
  });

  test('no passphrase: locked', () async {
    final pull = pullOver(
      await _remote(),
      sealed: (_) async =>
          throw const SyncLockedException(E2eLockReason.needsPassphrase),
    );
    expect(await pull.pull(), DesktopSyncStatus.locked);
  });

  test('a failing remote: not synced', () async {
    expect(await pullOver(BrokenRemote()).pull(), DesktopSyncStatus.notSynced);
  });

  test('pulls earned dates and free days and writes nothing remote', () async {
    final remote = await _remote();
    final before = Map<String, String>.from(remote.files);
    final free = FreeDayPool(
      LogStore(persistence: MemPersistence(), nodeId: 'desk'),
      deviceId: 'desk',
    );
    expect(await pullOver(remote, free: free).pull(), DesktopSyncStatus.synced);
    expect(await RampProgress.load(), {'2026-10-02', '2026-10-03'});
    expect(free.freeIsoDates(), ['2026-12-01']);
    expect(remote.files, before);
  });

  test('ReadOnlyStore drops every write', () async {
    final remote = MemRemote();
    final ro = ReadOnlyStore(remote);
    await ro.putFileText('a/b', 'x', message: 'm');
    await ro.deleteFile('a/b');
    expect(remote.files, isEmpty);
    expect(ro.refusedWrites, 2);
  });
}
