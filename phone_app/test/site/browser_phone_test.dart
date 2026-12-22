import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wake_alarm_sync/services/room_proof_settings.dart';
import 'package:wake_alarm_sync/services/session_store.dart';
import 'package:wake_alarm_sync/site/browser_phone.dart';
import 'package:wake_alarm_sync/site/sample_data.dart';

void main() {
  late SharedPreferences prefs;
  var now = DateTime(2026, 12, 22, 9);

  BrowserPhone phone() =>
      BrowserPhone(prefs: prefs, sendTag: (_) {}, now: () => now);

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    prefs = await SharedPreferences.getInstance();
    now = DateTime(2026, 12, 22, 9);
  });

  Future<void> call(BrowserPhone p, String method, [Object? args]) async {
    await p.handle(MethodCall(method, args));
  }

  test('a time already past rings the next day, and stays ringing', () async {
    final first = phone();
    await call(first, 'armSchedule', <Object?, Object?>{
      'hour': 7,
      'minute': 30,
    });
    expect(first.nextRing, DateTime(2026, 12, 23, 7, 30));
    first.tick();
    expect(first.ringing, isFalse);
    now = DateTime(2026, 12, 23, 7, 30);
    first.tick();
    expect(first.ringing, isTrue);

    final reloaded = phone();
    expect(reloaded.ringing, isTrue);
    await call(reloaded, 'dismiss');
    expect(phone().ringing, isFalse);
  });

  test('a re-ring fires after its deadline', () async {
    final p = phone();
    await call(p, 'armReRing', <Object?, Object?>{
      'atMillis': now.add(const Duration(minutes: 5)).millisecondsSinceEpoch,
    });
    p.tick();
    expect(p.ringing, isFalse);
    now = now.add(const Duration(minutes: 6));
    p.tick();
    expect(p.ringing, isTrue);
  });

  test('counting steps starts from zero', () async {
    final p = phone()..walk(5);
    await call(p, 'beginStepCount');
    expect(await p.handle(const MethodCall('stepCount')), 0);
    p.walk(5);
    expect(await p.handle(const MethodCall('stepCount')), 5);
  });

  test('samples are written once', () async {
    await seedSampleData(prefs, now);
    expect((await RoomProofSettings.load()).nfcTagIds, hasLength(2));
    final history = await SessionStore(prefs: prefs).history();
    expect(history, hasLength(7));
    expect(history.first.date, '2026-12-21');
    await seedSampleData(prefs, now.add(const Duration(days: 3)));
    expect(await SessionStore(prefs: prefs).history(), hasLength(7));
  });
}
