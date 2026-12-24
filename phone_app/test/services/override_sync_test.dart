import 'package:crdt_sync/crdt_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wake_alarm_sync/services/alarm_policy.dart';
import 'package:wake_alarm_sync/services/alarm_ramp.dart';
import 'package:wake_alarm_sync/services/alarm_sync_service.dart';
import 'package:wake_alarm_sync/services/override_sync.dart';
import 'package:wake_alarm_sync/services/settings_sync.dart';

import '../fake_day_pool_store.dart';

/// Pinned: a Friday evening, so the override fires on Saturday 2026-10-03.
final _now = DateTime(2026, 10, 2, 22);
const _fireDate = '2026-10-03';
final int _baseline = rampMinutesOn(DateTime(2026, 10, 3), const <String>{});

Future<AlarmSyncService> _open() =>
    AlarmSyncService.open(persistence: MemPersistence(), deviceId: 'this');

Hlc _at(DateTime at) =>
    Hlc.newTick('peer', wallTimeMsOverride: at.millisecondsSinceEpoch);

/// A log carrying [value] as the early override, stamped at [at].
Future<AlarmSyncService> _logWith(Object? value, {DateTime? at}) async {
  final service = await _open();
  await service.setFields({
    earlyOverrideField: value,
  }, _at(at ?? DateTime(2026, 10, 2, 21)));
  return service;
}

Future<int?> _override() async =>
    (await SharedPreferences.getInstance()).getInt(AlarmPolicy.kOverrideKey);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('stageOverride', () {
    test('an install that never set one contributes nothing', () async {
      final service = await _open();
      await stageLocalSettings(service);
      expect(service.field(earlyOverrideField), isNull);
    });

    test('a set override lands with its fire date at its stamp', () async {
      await AlarmPolicy.setEarlier(6, 15, now: _now);
      final service = await _open();
      await stageLocalSettings(service);
      final field = service.field(earlyOverrideField);
      expect(field?.$1, {'minutes': 375, 'fire_date': _fireDate});
      expect(field?.$2.wallTimeMs, _now.millisecondsSinceEpoch);
    });

    test('one set before the update is dated, stamped and staged', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        AlarmPolicy.kOverrideKey: 375,
      });
      final service = await _open();
      await stageOverride(service, now: _now);
      final field = service.field(earlyOverrideField);
      expect(field?.$1, {'minutes': 375, 'fire_date': _fireDate});
      expect(field?.$2.wallTimeMs, _now.millisecondsSinceEpoch);
      final policy = await AlarmPolicy.load(now: _now);
      expect(policy.hour * 60 + policy.minute, 375);

      // Staging again later must not restamp it.
      await stageOverride(service, now: _now.add(const Duration(hours: 1)));
      expect(
        service.field(earlyOverrideField)?.$2.wallTimeMs,
        _now.millisecondsSinceEpoch,
      );
    });

    test('an old override that is not in force stays unstaged', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        AlarmPolicy.kOverrideKey: _baseline,
      });
      final service = await _open();
      await stageOverride(service, now: _now);
      expect(service.field(earlyOverrideField), isNull);
    });

    test('a fired override stages as the cleared shape', () async {
      await AlarmPolicy.setEarlier(6, 15, now: _now);
      await AlarmPolicy.resetAfterFire(now: DateTime(2026, 10, 3, 6, 15));
      final service = await _open();
      await stageLocalSettings(service);
      expect(service.field(earlyOverrideField)?.$1, {
        'minutes': null,
        'fire_date': null,
      });
    });
  });

  group('applySyncedOverride', () {
    test('a pending, earlier override is restored', () async {
      final service = await _logWith({'minutes': 360, 'fire_date': _fireDate});
      await applySyncedOverride(service, now: _now);
      expect(await _override(), 360);
      final policy = await AlarmPolicy.load(now: _now);
      expect(policy.hour * 60 + policy.minute, 360);
      expect(policy.isOverridden, isTrue);
    });

    test('a fire date already gone is ignored', () async {
      final service = await _logWith({
        'minutes': 360,
        'fire_date': '2026-10-01',
      });
      await applySyncedOverride(service, now: _now);
      expect(await _override(), isNull);
    });

    test('the date an early alarm already fired on is ignored', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        AlarmPolicy.kConsumedDateKey: _fireDate,
      });
      final service = await _logWith({'minutes': 360, 'fire_date': _fireDate});
      await applySyncedOverride(service, now: _now);
      expect(await _override(), isNull);
    });

    test("one not earlier than that day's baseline is ignored", () async {
      final service = await _logWith({
        'minutes': _baseline,
        'fire_date': _fireDate,
      });
      await applySyncedOverride(service, now: _now);
      expect(await _override(), isNull);
    });

    test('a log copy older than the local edit is ignored', () async {
      await AlarmPolicy.setEarlier(6, 45, now: _now);
      final service = await _logWith({
        'minutes': 300,
        'fire_date': _fireDate,
      }, at: DateTime(2026, 10, 2, 12));
      await applySyncedOverride(service, now: _now);
      expect(await _override(), 405);
    });

    test('a newer clear clears the local override', () async {
      await AlarmPolicy.setEarlier(6, 45, now: _now);
      final service = await _logWith(const {
        'minutes': null,
        'fire_date': null,
      }, at: DateTime(2026, 10, 2, 23));
      await applySyncedOverride(service, now: _now);
      expect(await _override(), isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(AlarmPolicy.kOverrideDateKey), isNull);
    });

    test('a malformed value is left alone', () async {
      await AlarmPolicy.setEarlier(6, 45, now: _now);
      final service = await _logWith('garbage', at: DateTime(2026, 10, 2, 23));
      await applySyncedOverride(service, now: _now);
      expect(await _override(), 405);
    });
  });
}
