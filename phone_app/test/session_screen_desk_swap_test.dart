import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wake_alarm_sync/screens/session_screen.dart';
import 'package:wake_alarm_sync/services/alarm_scheduler.dart';
import 'package:wake_alarm_sync/services/morning_session.dart';
import 'package:wake_alarm_sync/services/session_store.dart';
import 'package:wake_alarm_sync/services/session_tag_settings.dart';

/// The desk tag tore on 2026-12-29 with the session live and Settings shut.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<MethodCall> calls;
  late DateTime now;

  void mockChannel() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel(AlarmScheduler.channelName),
          (call) async {
            calls.add(call);
            if (call.method == 'hasNfc') return true;
            if (call.method == 'isRinging') return false;
            return null;
          },
        );
  }

  /// Delivers a tag from the platform side, as `NfcReader` does.
  Future<void> tap(String tagId) async {
    const codec = StandardMethodCodec();
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          AlarmScheduler.channelName,
          codec.encodeMethodCall(MethodCall('onNfcTag', tagId)),
          (_) {},
        );
  }

  List<String> methods() => calls.map((c) => c.method).toList();

  setUp(() async {
    calls = <MethodCall>[];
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

  const button = Key('session-replace-desk-tag');

  /// A tag is saved before the screen redraws, which takes a few frames.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }
  }

  /// Walks the session to the desk leg.
  Future<void> reachDesk(WidgetTester tester) async {
    await pumpSession(tester);
    await logWeight(tester, '72');
    await tap('bath');
    await settle(tester);
    expect(find.byKey(button), findsNothing);
    now = now.add(const Duration(minutes: 9));
    await tap('ward');
    await settle(tester);
  }

  Future<List<String>> tagIds() async =>
      (await SessionTagSettings.load()).tagIds;

  testWidgets('a new tag replaces the torn one and ends the session', (
    tester,
  ) async {
    await reachDesk(tester);
    await tester.tap(find.byKey(button));
    await tester.pump();
    await tap('card');
    await settle(tester);
    expect(await tagIds(), <String>['bath', 'ward', 'card']);
    final done = (await SessionStore().history()).single;
    expect(done.passedAt, contains(SessionLeg.atDesk));
    expect(done.isActive, isFalse);
    expect(methods(), contains('finishSession'));
    expect(methods(), isNot(contains('ringNow')));
  });

  testWidgets('an unknown tag does nothing until the button is pressed', (
    tester,
  ) async {
    await reachDesk(tester);
    await tap('card');
    await settle(tester);
    expect(await tagIds(), <String>['bath', 'ward', 'desk']);
    expect((await SessionStore().loadCurrent())!.currentLeg, SessionLeg.atDesk);
  });

  testWidgets('a tag from another room is no replacement', (tester) async {
    await reachDesk(tester);
    await tester.tap(find.byKey(button));
    await tester.pump();
    await tap('ward');
    await settle(tester);
    expect(await tagIds(), <String>['bath', 'ward', 'desk']);
    expect((await SessionStore().loadCurrent())!.currentLeg, SessionLeg.atDesk);
  });

  testWidgets('the PC can register a new tag for any room', (tester) async {
    await reachDesk(tester);
    await tap('register:bathroom:card');
    await tap('register:cellar:other');
    await tap('register:desk:ward');
    await settle(tester);
    expect(await tagIds(), <String>['card', 'ward', 'desk']);
    expect((await SessionStore().loadCurrent())!.currentLeg, SessionLeg.atDesk);
    await tap('register:desk:new');
    await settle(tester);
    await tap('new');
    await settle(tester);
    expect(await tagIds(), <String>['card', 'ward', 'new']);
    expect((await SessionStore().history()).single.isActive, isFalse);
  });

  testWidgets('the PC can stand in for a dead desk tag', (tester) async {
    await reachDesk(tester);
    await tap('backup:desk');
    await settle(tester);
    final done = (await SessionStore().history()).single;
    expect(done.isActive, isFalse);
    expect(await tagIds(), <String>['bath', 'ward', 'desk']);
  });
}
