import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wake_alarm_sync/screens/session_screen.dart';
import 'package:wake_alarm_sync/services/alarm_scheduler.dart';
import 'package:wake_alarm_sync/services/morning_session.dart';
import 'package:wake_alarm_sync/services/session_store.dart';
import 'package:wake_alarm_sync/services/session_tag_settings.dart';

/// Every tag is dead and no barcode is saved: a walk passes the leg.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<MethodCall> calls;
  late DateTime now;
  late int steps;

  void mockChannel() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel(AlarmScheduler.channelName),
          (call) async {
            calls.add(call);
            if (call.method == 'stepCount') return steps;
            if (call.method == 'hasNfc') return true;
            if (call.method == 'isRinging') return false;
            return null;
          },
        );
  }

  List<String> methods() => calls.map((c) => c.method).toList();

  setUp(() async {
    calls = <MethodCall>[];
    steps = 0;
    now = DateTime(2026, 9, 17, 8, 4);
    SharedPreferences.setMockInitialValues(<String, Object>{});
    mockChannel();
    await SessionTagSettings.replaceAll(<String>['bath', 'ward', 'desk'], '');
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

  const button = Key('session-walk');

  Future<SessionLeg?> leg() async =>
      (await SessionStore().loadCurrent())!.currentLeg;

  Future<void> startWalk(WidgetTester tester) async {
    steps = 0;
    await tester.ensureVisible(find.byKey(button));
    await tester.tap(find.byKey(button));
    await tester.pump();
  }

  Future<void> walkTo(WidgetTester tester, int count) async {
    steps = count;
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
  }

  testWidgets('walks alone carry the whole morning, in order', (tester) async {
    await pumpSession(tester);
    expect(find.byKey(button), findsNothing, reason: 'the weigh-in is first');
    await logWeight(tester, '72');

    await startWalk(tester);
    expect(methods(), contains('beginStepCount'));
    await walkTo(tester, 99);
    expect(find.text('99/100'), findsOneWidget);
    expect(await leg(), SessionLeg.bathroomIn);
    await walkTo(tester, 100);
    expect(await leg(), SessionLeg.showerDone);

    // The shower's 8 minutes hold for a walk too.
    now = now.add(const Duration(minutes: 3));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(button), findsNothing);

    now = now.add(const Duration(minutes: 6));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    // The last walk's steps buy nothing on this leg.
    expect(find.text('0/100'), findsOneWidget);
    await walkTo(tester, 500);
    expect(await leg(), SessionLeg.showerDone);
    await startWalk(tester);
    await walkTo(tester, 100);
    expect(await leg(), SessionLeg.dressed);
    await startWalk(tester);
    await walkTo(tester, 100);
    expect(await leg(), SessionLeg.atDesk);
    await startWalk(tester);
    await walkTo(tester, 100);
    final done = (await SessionStore().history()).single;
    expect(done.outcome, SessionOutcome.completed);
    expect(methods().where((m) => m == 'beginStepCount'), hasLength(4));
    expect(methods(), contains('finishSession'));
    expect(methods(), isNot(contains('ringNow')));
  });

  testWidgets('the typed weight outlives a slow walk, not a stop', (
    tester,
  ) async {
    await pumpSession(tester);
    await logWeight(tester, '72');
    now = now.add(const Duration(seconds: 110));
    await startWalk(tester);
    for (final count in <int>[30, 60, 90]) {
      now = now.add(const Duration(seconds: 100));
      await walkTo(tester, count);
      expect(find.text('$count/100'), findsOneWidget);
    }
    // Standing still for longer than the weight lasts.
    now = now.add(const Duration(seconds: 121));
    await walkTo(tester, 90);
    expect(find.byKey(button), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
    expect(await leg(), SessionLeg.bathroomIn);

    await logWeight(tester, '72');
    await startWalk(tester);
    now = now.add(const Duration(seconds: 100));
    await walkTo(tester, 100);
    expect(await leg(), SessionLeg.showerDone);
    expect((await SessionStore().loadCurrent())!.weightKg, 72);
  });

  testWidgets('a tag still ends a leg in the middle of a walk', (tester) async {
    await pumpSession(tester);
    await logWeight(tester, '72');
    await startWalk(tester);
    await walkTo(tester, 40);
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      AlarmScheduler.channelName,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('onNfcTag', 'bath'),
      ),
      (_) {},
    );
    await tester.pump();
    expect(await leg(), SessionLeg.showerDone);
    await walkTo(tester, 100);
    expect(await leg(), SessionLeg.showerDone);
  });

  testWidgets('no step reading shows, and passes nothing', (tester) async {
    await pumpSession(tester);
    await logWeight(tester, '72');
    await startWalk(tester);
    await walkTo(tester, -1);
    expect(find.byIcon(Icons.sensors_off), findsOneWidget);
    expect(await leg(), SessionLeg.bathroomIn);
  });
}
