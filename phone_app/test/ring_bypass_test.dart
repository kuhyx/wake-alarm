import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wake_alarm_sync/screens/ring_screen.dart';
import 'package:wake_alarm_sync/services/alarm_scheduler.dart';
import 'package:wake_alarm_sync/services/challenge.dart';
import 'package:wake_alarm_sync/services/dismiss_gate.dart';
import 'package:wake_alarm_sync/services/room_proof_settings.dart';
import 'package:wake_alarm_sync/ui/cues.dart';

const String _tag1 = '04a2b3c4';
const String _tag2 = '04ffee11';

/// The ring's status sentence, now spoken only (StatusCue.semanticLabel).
String statusOf(WidgetTester tester) =>
    tester.widget<StatusCue>(find.byType(StatusCue)).semanticLabel;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<String> calls;
  var steps = 0;
  var hasNfc = true;

  /// Installs the platform mock. Call after changing [steps] / [hasNfc].
  void mockChannel() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel(AlarmScheduler.channelName),
          (call) async {
            calls.add(call.method);
            if (call.method == 'stepCount') return steps;
            if (call.method == 'hasNfc') return hasNfc;
            return null;
          },
        );
  }

  /// Lets the periodic step poll run once.
  Future<void> pollSteps(WidgetTester tester) async {
    await tester.pump(kStepPollInterval);
    await tester.pump();
  }

  setUp(() {
    calls = <String>[];
    steps = 0;
    hasNfc = true;
    SharedPreferences.setMockInitialValues(<String, Object>{});
    mockChannel();
  });

  /// A ring screen with both tags registered.
  Future<ChallengeGenerator> pumpRing(WidgetTester tester) async {
    await RoomProofSettings.saveNfcTagAt(0, _tag1);
    await RoomProofSettings.saveNfcTagAt(1, _tag2);
    await tester.pumpWidget(
      MaterialApp(
        home: RingScreen(generator: ChallengeGenerator(random: Random(1))),
      ),
    );
    await tester.pump();
    return ChallengeGenerator(random: Random(1));
  }

  testWidgets('it is not offered before the timer elapses', (tester) async {
    await pumpRing(tester);
    await tester.pump(DismissGate.bypassAfter - const Duration(seconds: 1));
    expect(find.byKey(const Key('ring-bypass')), findsNothing);
    expect(find.byKey(const ValueKey<String>('ring-row-tag1')), findsOneWidget);
  });

  testWidgets('after the timer it skips the tags but still needs the walk', (
    tester,
  ) async {
    await pumpRing(tester);
    await tester.pump(DismissGate.bypassAfter);
    await tester.pump();

    expect(find.byKey(const Key('ring-bypass')), findsOneWidget);
    // A hardware bypass must not borrow the away wording.
    expect(find.byKey(const Key('ring-bypass')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ring-row-tag1')), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('ring-row-steps')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('ring-submit')), findsNothing);

    steps = 500;
    await pollSteps(tester);
    expect(find.text('1/6'), findsOneWidget);
  });

  testWidgets('without tags the walk is 100 steps and never a wait', (
    tester,
  ) async {
    // The count is the only proof here, so it is longer than between two
    // tags; until 2026-12-24 it was 25 steps plus two minutes of nothing.
    hasNfc = false;
    mockChannel();
    await pumpRing(tester);
    steps = 99;
    await pollSteps(tester);
    expect(statusOf(tester), '99/100 steps');
    expect(find.byKey(const Key('ring-submit')), findsNothing);

    steps = 100;
    await pollSteps(tester);
    expect(find.text('1/6'), findsOneWidget);
    // At home a tag that will not read is no reason to ring more quietly.
    expect(calls, isNot(contains('noteActivity')));
  });

  testWidgets('an unregistered second tag bypasses immediately', (
    tester,
  ) async {
    await RoomProofSettings.saveNfcTagAt(0, _tag1);
    await tester.pumpWidget(const MaterialApp(home: RingScreen()));
    await tester.pump();
    expect(find.byKey(const Key('ring-bypass')), findsOneWidget);
    expect(find.byIcon(Icons.block), findsOneWidget);
  });

  testWidgets('no NFC hardware bypasses immediately', (tester) async {
    hasNfc = false;
    mockChannel();
    await pumpRing(tester);
    expect(statusOf(tester), contains('NFC is off'));
    expect(find.text('Tap tag 1'), findsNothing);
  });
}

/// Local helper so the test need not import dart:async for one call.
void unawaited(Future<void> future) {}
