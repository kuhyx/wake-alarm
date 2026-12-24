import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wake_alarm_sync/services/alarm_scheduler.dart';
import 'package:wake_alarm_sync/services/ring_quiet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(AlarmScheduler.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <String>[];

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('it reports nothing until enabled', () {
    RingQuiet()
      ..onSteps(10)
      ..onAnswering();
    expect(calls, isEmpty);
  });

  test('only new steps count', () async {
    final quiet = RingQuiet()..enabled = true;
    <int>[0, 5, 5, 6].forEach(quiet.onSteps);
    await pumpEventQueue();
    expect(calls, <String>['noteActivity', 'noteActivity']);
  });

  test('a platform that cannot do it never breaks the dismiss', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'boom'),
    );
    (RingQuiet()..enabled = true).onAnswering();
    await pumpEventQueue();

    messenger.setMockMethodCallHandler(channel, null);
    (RingQuiet()..enabled = true).onAnswering();
    await pumpEventQueue();
  });
}
