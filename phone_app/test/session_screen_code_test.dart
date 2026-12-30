import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wake_alarm_sync/screens/session_screen.dart';
import 'package:wake_alarm_sync/services/alarm_scheduler.dart';
import 'package:wake_alarm_sync/services/morning_session.dart';
import 'package:wake_alarm_sync/services/session_store.dart';
import 'package:wake_alarm_sync/services/session_tag_settings.dart';

import 'fake_code_camera.dart';

/// Every tag is dead, or NFC itself is: the camera reads the backup codes.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<MethodCall> calls;
  late DateTime now;
  late FakeCodeCamera camera;

  void mockChannel() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel(AlarmScheduler.channelName),
          (call) async {
            calls.add(call);
            if (call.method == 'hasNfc') return false;
            if (call.method == 'isRinging') return false;
            return null;
          },
        );
  }

  List<String> methods() => calls.map((c) => c.method).toList();

  setUp(() async {
    calls = <MethodCall>[];
    now = DateTime(2026, 9, 17, 8, 4);
    SharedPreferences.setMockInitialValues(<String, Object>{});
    mockChannel();
    await SessionTagSettings.replaceAll(<String>[
      ...<String>['bath', 'ward', 'desk'],
      ...<String>['code:B', 'code:W', 'code:D'],
    ], '');
    camera = FakeCodeCamera()..install();
  });

  Future<void> pumpSession(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        routes: <String, WidgetBuilder>{
          '/': (_) =>
              SessionScreen(clock: () => now, publish: () async => 'pushed'),
          '/ring': (_) => const Scaffold(body: Text('RING')),
        },
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  /// Taps energy 3 (required since the check-in) and submits [kg].
  Future<void> logWeight(WidgetTester tester, String kg) async {
    await tester.tap(find.widgetWithText(ChoiceChip, '3'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), kg);
    await tester.tap(find.byKey(const Key('session-log-weight')));
    await tester.pump();
  }

  const button = Key('session-scan-code');

  Future<void> scan(WidgetTester tester, List<String> codes) async {
    await tester.ensureVisible(find.byKey(button));
    await tester.tap(find.byKey(button));
    await tester.pump();
    await tester.pump();
    expect(camera.running, isTrue);
    await camera.show(tester, codes);
  }

  Future<SessionLeg?> leg() async =>
      (await SessionStore().loadCurrent())!.currentLeg;

  testWidgets('codes alone carry the whole morning, in order', (tester) async {
    await pumpSession(tester);
    expect(find.byKey(button), findsNothing);
    await logWeight(tester, '72');
    await scan(tester, <String>['B']);
    expect(await leg(), SessionLeg.showerDone);
    expect(camera.running, isFalse);

    // The shower's 8 minutes hold for a code too.
    now = now.add(const Duration(minutes: 3));
    await scan(tester, <String>['B']);
    expect(await leg(), SessionLeg.showerDone);

    now = now.add(const Duration(minutes: 6));
    await scan(tester, <String>['B']);
    expect(await leg(), SessionLeg.dressed);
    await scan(tester, <String>['W']);
    expect(await leg(), SessionLeg.atDesk);
    await scan(tester, <String>['D']);
    final done = (await SessionStore().history()).single;
    expect(done.outcome, SessionOutcome.completed);
    expect(methods(), contains('finishSession'));
    expect(methods(), isNot(contains('ringNow')));
  });

  testWidgets('a stranger code leaves the camera on', (tester) async {
    await pumpSession(tester);
    await logWeight(tester, '72');
    await scan(tester, <String>['shampoo']);
    expect(camera.running, isTrue);
    expect(await leg(), SessionLeg.bathroomIn);
    await camera.show(tester, <String>['shampoo', 'B']);
    expect(await leg(), SessionLeg.showerDone);
  });

  for (final (why, breakIt) in <(String, void Function())>[
    ('forbidden', () => camera.allowed = false),
    ('missing', () => camera.works = false),
  ]) {
    testWidgets('a $why camera says so and can be closed', (tester) async {
      breakIt();
      await pumpSession(tester);
      await logWeight(tester, '72');
      await tester.tap(find.byKey(button));
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      expect(find.byIcon(Icons.no_photography), findsOneWidget);
      await tester.ensureVisible(find.byKey(button));
      await tester.tap(find.byKey(button));
      await tester.pump();
      expect(find.byIcon(Icons.no_photography), findsNothing);
    });
  }

  testWidgets('no button without a saved code', (tester) async {
    await SessionTagSettings.replaceAll(<String>['bath', 'ward', 'desk'], '');
    await pumpSession(tester);
    expect(find.byKey(button), findsNothing);
  });
}
