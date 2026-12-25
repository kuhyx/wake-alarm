import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wake_alarm_sync/screens/ring_screen.dart';
import 'package:wake_alarm_sync/services/alarm_scheduler.dart';
import 'package:wake_alarm_sync/services/challenge.dart';
import 'package:wake_alarm_sync/services/dismiss_gate.dart';
import 'package:wake_alarm_sync/services/home_location_settings.dart';
import 'package:wake_alarm_sync/services/room_proof_settings.dart';
import 'package:wake_alarm_sync/ui/cues.dart';

const String _tag1 = '04a2b3c4';
const String _tag2 = '04ffee11';

/// The ring's status sentence, now spoken only (StatusCue.semanticLabel).
String statusOf(WidgetTester tester) =>
    tester.widget<StatusCue>(find.byType(StatusCue)).semanticLabel;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  var steps = 0;
  Map<String, Object?>? presence;
  final logged = <String>[];
  final awayDetails = <Object?>[];
  double? fix;
  var quieted = 0;

  void mockChannel() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel(AlarmScheduler.channelName),
          (call) async {
            if (call.method == 'stepCount') return steps;
            if (call.method == 'hasNfc') return true;
            if (call.method == 'noteActivity') quieted++;
            if (call.method == 'readPresence') {
              final withFix = (call.arguments as Map)['withFix'] == true;
              return withFix ? {...?presence, 'distanceMeters': fix} : presence;
            }
            if (call.method == 'appendEvent') {
              final event = call.arguments as Map;
              logged.add('${event['kind']}');
              if (event['kind'] == 'away') {
                awayDetails.add((event['data'] as Map)['detail']);
              }
            }
            return null;
          },
        );
  }

  setUp(() {
    steps = 0;
    presence = null;
    logged.clear();
    awayDetails.clear();
    fix = null;
    quieted = 0;
    SharedPreferences.setMockInitialValues(<String, Object>{});
    mockChannel();
  });

  /// A ring screen with both tags registered.
  Future<void> pumpRing(WidgetTester tester) async {
    await RoomProofSettings.saveNfcTagAt(0, _tag1);
    await RoomProofSettings.saveNfcTagAt(1, _tag2);
    await tester.pumpWidget(
      MaterialApp(
        home: RingScreen(generator: ChallengeGenerator(random: Random(1))),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('at home the strict sequence is unchanged', (tester) async {
    await HomeLocationSettings.capture(ssid: 'Orange_Home');
    presence = <String, Object?>{'ssid': 'Orange_Home', 'reason': 'ok'};
    await pumpRing(tester);

    expect(find.byKey(const ValueKey<String>('ring-row-tag1')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ring-row-tag2')), findsOneWidget);
    expect(logged, isNot(contains('away')));
  });

  testWidgets('away it skips the tags, keeps the walk, and asks 3', (
    tester,
  ) async {
    await HomeLocationSettings.capture(ssid: 'Orange_Home');
    presence = <String, Object?>{'ssid': 'Hotel_Guest', 'reason': 'ok'};
    await pumpRing(tester);

    expect(find.byKey(const Key('ring-bypass')), findsWidgets);
    // The persistent line, not the status that the step poll overwrites.
    expect(statusOf(tester), contains('Away from home'));
    expect(statusOf(tester), isNot(contains('Tags unavailable')));
    expect(logged, contains('away'), reason: 'the PC must hear of it');
    expect(find.text('Tap tag 1'), findsNothing);
    expect(find.text('Tap tag 2'), findsNothing);
    // The walk is never skipped: away is where the tags are, not the bed.
    expect(
      find.byKey(const ValueKey<String>('ring-row-steps')),
      findsOneWidget,
    );

    steps = 500;
    await tester.pump(kStepPollInterval);
    await tester.pump();
    expect(find.text('1/3'), findsOneWidget);
  });

  testWidgets('on a foreign Wi-Fi the PC hears the distance as well', (
    tester,
  ) async {
    await HomeLocationSettings.capture(ssid: 'Orange_Home', lat: 52, lon: 21);
    presence = <String, Object?>{'ssid': 'Hotel_Guest', 'reason': 'ok'};
    fix = 266000;
    await pumpRing(tester);
    await tester.pump(kStepPollInterval);

    // At once without it, then with it: the ring never waits for a fix.
    expect(awayDetails, [
      'on Hotel_Guest, not the home Wi-Fi',
      '266 km from home',
    ]);
  });

  testWidgets('a distance the verdict already gave is sent once', (
    tester,
  ) async {
    await HomeLocationSettings.capture(ssid: 'Orange_Home', lat: 52, lon: 21);
    fix = 266000;
    presence = <String, Object?>{'distanceMeters': fix, 'reason': 'ok'};
    await pumpRing(tester);
    await tester.pump(kStepPollInterval);

    expect(awayDetails, ['266 km from home']);
  });

  testWidgets('the five-minute timer does not bump an away morning to 6', (
    tester,
  ) async {
    await HomeLocationSettings.capture(ssid: 'Orange_Home');
    presence = <String, Object?>{'ssid': 'Hotel_Guest', 'reason': 'ok'};
    await pumpRing(tester);

    steps = 500;
    await tester.pump(kStepPollInterval);
    await tester.pump();
    expect(find.text('1/3'), findsOneWidget);

    // An away morning routinely outlasts the bypass timer.
    await tester.pump(DismissGate.bypassAfter);
    await tester.pump();
    expect(find.text('1/3'), findsOneWidget);
    expect(find.text('1/6'), findsNothing);
  });

  testWidgets('unreadable presence is away, per the chosen fail mode', (
    tester,
  ) async {
    await HomeLocationSettings.capture(ssid: 'Orange_Home');
    presence = <String, Object?>{'reason': 'no-permission'};
    await pumpRing(tester);

    expect(statusOf(tester), contains('location permission denied'));
    expect(logged, isNot(contains('away')), reason: 'a guess stays here');
    expect(find.text('Tap tag 1'), findsNothing);
  });

  testWidgets('away wins over missing tags, so the count stays 3', (
    tester,
  ) async {
    // Ordering regression: if the missing-tag bypass were applied first it
    // would latch 6, and the away verdict arriving later could not lower it.
    await HomeLocationSettings.capture(ssid: 'Orange_Home');
    presence = <String, Object?>{'ssid': 'Hotel_Guest', 'reason': 'ok'};
    await RoomProofSettings.saveNfcTagAt(0, _tag1);
    await tester.pumpWidget(const MaterialApp(home: RingScreen()));
    await tester.pump();
    await tester.pump();

    steps = 500;
    await tester.pump(kStepPollInterval);
    await tester.pump();
    expect(find.text('1/3'), findsOneWidget);
  });

  testWidgets('away the walk is 100 steps with a live count and no wait', (
    tester,
  ) async {
    await HomeLocationSettings.capture(ssid: 'Orange_Home');
    presence = <String, Object?>{'ssid': 'Hotel_Guest', 'reason': 'ok'};
    await pumpRing(tester);
    expect(find.text('100'), findsOneWidget);

    steps = 37;
    await tester.pump(kStepPollInterval);
    await tester.pump();
    expect(find.text('37/100'), findsOneWidget);

    steps = 100;
    await tester.pump(kStepPollInterval);
    await tester.pump();
    expect(find.text('1/3'), findsOneWidget);
  });

  testWidgets('away the ring quiets for steps and typing, not for idling', (
    tester,
  ) async {
    await HomeLocationSettings.capture(ssid: 'Orange_Home');
    presence = <String, Object?>{'ssid': 'Hotel_Guest', 'reason': 'ok'};
    await pumpRing(tester);
    await tester.pump(kStepPollInterval);
    expect(quieted, 0, reason: 'nobody has moved yet');

    steps = 10;
    await tester.pump(kStepPollInterval);
    expect(quieted, 1);
    await tester.pump(kStepPollInterval * 3);
    expect(quieted, 1, reason: 'the same count is standing still');

    steps = 100;
    await tester.pump(kStepPollInterval);
    await tester.pump();
    final before = quieted;
    await tester.enterText(find.byType(TextField), '4');
    expect(quieted, greaterThan(before));
  });

  testWidgets('the answer field keeps the focus from question to question', (
    tester,
  ) async {
    await HomeLocationSettings.capture(ssid: 'Orange_Home');
    presence = <String, Object?>{'ssid': 'Hotel_Guest', 'reason': 'ok'};
    await pumpRing(tester);
    steps = 100;
    await tester.pump(kStepPollInterval);
    await tester.pump();
    bool focused() => tester
        .state<EditableTextState>(find.byType(EditableText))
        .widget
        .focusNode
        .hasFocus;
    expect(focused(), isTrue);

    // Enter on the keyboard, which closes it unless the field says otherwise.
    await tester.enterText(find.byType(TextField), 'wrong');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.text('wrong'), findsNothing, reason: 'it was submitted');
    expect(focused(), isTrue);

    await tester.enterText(find.byType(TextField), 'wrong');
    await tester.tap(find.byKey(const Key('ring-submit')));
    await tester.pump();
    expect(find.text('wrong'), findsNothing, reason: 'it was submitted');
    expect(focused(), isTrue);
  });

  testWidgets('at home walking does not quiet the ring', (tester) async {
    await HomeLocationSettings.capture(ssid: 'Orange_Home');
    presence = <String, Object?>{'ssid': 'Orange_Home', 'reason': 'ok'};
    await pumpRing(tester);
    // Past the five-minute bypass, so the steps stage is live.
    await tester.pump(DismissGate.bypassAfter);
    steps = 60;
    await tester.pump(kStepPollInterval);
    await tester.pump();
    expect(statusOf(tester), '60/100 steps');
    expect(quieted, 0);
  });
}
