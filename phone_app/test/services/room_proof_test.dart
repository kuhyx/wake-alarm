import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wake_alarm_sync/services/alarm_scheduler.dart';
import 'package:wake_alarm_sync/services/room_proof.dart';
import 'package:wake_alarm_sync/services/room_proof_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AlarmScheduler scheduler;
  var steps = 0;

  setUp(() {
    const channel = MethodChannel(AlarmScheduler.channelName);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'stepCount') return steps;
          return null;
        });
    scheduler = AlarmScheduler(channel: channel);
  });

  const twoTags = RoomProofSettings(nfcTagIds: <String>['tag-1', 'tag-2']);

  group('NFC', () {
    test('a matching registered tag satisfies its own slot', () {
      final proof = RoomProof(scheduler: scheduler, settings: twoTags);
      final result = proof.checkNfc('tag-1', slot: 0);
      expect(result.satisfied, isTrue);
      expect(result.kind, RoomProofKind.nfc);
    });

    test('a different tag does not', () {
      final proof = RoomProof(scheduler: scheduler, settings: twoTags);
      expect(proof.checkNfc('tag-9', slot: 0).satisfied, isFalse);
    });

    test('the OTHER registered tag does not satisfy this slot', () {
      // Two locations must stay two locations: if tag 2 could pass stage 1
      // the walk between them would be optional.
      final proof = RoomProof(scheduler: scheduler, settings: twoTags);
      final result = proof.checkNfc('tag-2', slot: 0);
      expect(result.satisfied, isFalse);
      expect(result.detail, contains('Not tag 1'));
    });

    test('each slot matches only its own tag', () {
      final proof = RoomProof(scheduler: scheduler, settings: twoTags);
      expect(proof.checkNfc('tag-2', slot: 1).satisfied, isTrue);
      expect(proof.checkNfc('tag-1', slot: 1).satisfied, isFalse);
    });

    test('no registered tag means NFC cannot satisfy, not that all pass', () {
      final proof = RoomProof(scheduler: scheduler);
      final result = proof.checkNfc('tag-1', slot: 0);
      expect(result.satisfied, isFalse);
      expect(result.detail, contains('No tag 1 registered'));
    });

    test('an empty registered tag is treated as unregistered', () {
      final proof = RoomProof(scheduler: scheduler);
      expect(proof.checkNfc('', slot: 0).satisfied, isFalse);
    });
  });

  group('steps', () {
    test('reports the sensor being unavailable', () async {
      steps = -1;
      final result = await RoomProof(scheduler: scheduler).checkSteps();
      expect(result.satisfied, isFalse);
      expect(result.detail, contains('unavailable'));
      expect(result.steps, 0);
    });

    test('too few steps does not satisfy', () async {
      steps = 5;
      final result = await RoomProof(scheduler: scheduler).checkSteps();
      expect(result.satisfied, isFalse);
      expect(result.detail, '5/${RoomProof.requiredSteps} steps');
      expect(result.steps, 5);
    });

    test('between two tags the short walk satisfies', () async {
      steps = RoomProof.requiredSteps;
      final result = await RoomProof(scheduler: scheduler).checkSteps();
      expect(result.satisfied, isTrue);
      expect(result.kind, RoomProofKind.steps);
    });

    test('with the tags skipped only the long walk satisfies', () async {
      final proof = RoomProof(scheduler: scheduler);
      steps = RoomProof.requiredStepsNoTags - 1;
      expect((await proof.checkSteps(tagsSkipped: true)).satisfied, isFalse);
      steps = RoomProof.requiredStepsNoTags;
      expect((await proof.checkSteps(tagsSkipped: true)).satisfied, isTrue);
    });
  });
}
