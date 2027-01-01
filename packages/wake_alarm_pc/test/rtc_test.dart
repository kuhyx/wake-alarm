import 'dart:convert';

import 'package:test/test.dart';

import 'fakes.dart';

int _epoch(DateTime at) => at.millisecondsSinceEpoch ~/ 1000;

void main() {
  late FakePc pc;
  void at(DateTime now) {
    pc = FakePc(now);
    addTearDown(pc.remove);
  }

  final wednesdayEvening = DateTime(2026, 12, 16, 21);
  final thursday = _epoch(DateTime(2026, 12, 17, 6, 50));
  final set = 'sudo -n /usr/sbin/rtcwake -m no -t $thursday';
  const clear = 'sudo -n /usr/sbin/rtcwake -m disable';

  Future<int> arm() async => (await pc.run(['rtc', '--arm'])).$1;

  test('the PC wakes 10 minutes before the alarm of a workday', () async {
    at(wednesdayEvening);
    expect(await arm(), 0);
    expect(pc.commands.lines, [set]);
    expect(jsonDecode(pc.home.rtcArmed.readAsStringSync()), {
      'epoch': thursday,
      'target_date': '2026-12-17',
    });
  });

  test('an alarm that is set is not set again', () async {
    at(wednesdayEvening);
    pc.clockFile.writeAsStringSync('${thursday + 30}\n');
    expect(await arm(), 0);
    expect(pc.commands.lines, isEmpty);
    expect(pc.events, ['rtc_armed']);
    await arm();
    expect(pc.events, ['rtc_armed']);
  });

  test('from the waking on, the next morning counts', () async {
    at(DateTime(2026, 12, 16, 6, 50));
    expect(await arm(), 0);
    expect(pc.commands.lines, [set]);
  });

  test('a clock that refuses gives an error', () async {
    at(wednesdayEvening);
    pc.commands.broken.add('rtcwake');
    expect(await arm(), 1);
    expect(pc.events, ['rtc_skip']);
    expect(pc.home.rtcArmed.existsSync(), isFalse);
  });

  for (final (why, now, day) in [
    ('a Friday', DateTime(2026, 12, 17, 12), null),
    ('a free day', wednesdayEvening, 'free'),
    ('a sick day', wednesdayEvening, 'sick'),
  ]) {
    test('$why needs no waking', () async {
      at(now);
      if (day == 'free') pc.days.freeDays.add('2026-12-17');
      if (day == 'sick') pc.days.sickDays.add('2026-12-17');
      expect(await arm(), 0);
      expect(pc.commands.lines, isEmpty);
      expect(pc.events, ['rtc_skip']);
    });
  }

  group('a day that becomes free', () {
    setUp(() async {
      at(wednesdayEvening);
      await arm();
      pc.commands.lines.clear();
      pc.days.freeDays.add('2026-12-17');
    });

    test('clears our alarm', () async {
      pc.clockFile.writeAsStringSync('$thursday');
      expect(await arm(), 0);
      expect(pc.commands.lines, [clear]);
      expect(pc.home.rtcArmed.existsSync(), isFalse);
      expect(pc.events.last, 'rtc_disarmed');
    });

    test('keeps the record when the clock refuses', () async {
      pc.clockFile.writeAsStringSync('$thursday');
      pc.commands.broken.add('rtcwake');
      expect(await arm(), 0);
      expect(pc.home.rtcArmed.existsSync(), isTrue);
    });

    test("never clears someone else's alarm", () async {
      pc.clockFile.writeAsStringSync('${thursday - 3600}');
      expect(await arm(), 0);
      expect(pc.commands.lines, isEmpty);
      expect(pc.home.rtcArmed.existsSync(), isFalse);
    });
  });

  test('a dry run and a look change nothing', () async {
    at(wednesdayEvening);
    final (code, said) = await pc.run(['rtc', '--dry-run']);
    expect(code, 0);
    expect(said, contains('ARM 2026-12-17 (stick day)'));
    expect(
      (await pc.run(['rtc', '--dry-run', '--at', '2026-12-17T12:00'])).$2,
      contains('skip 2026-12-18 (Fri is not a stick day)'),
    );
    expect((await pc.run(['rtc', '--show'])).$2, contains('armed by us: none'));
    expect(pc.commands.lines, isEmpty);
    expect(pc.home.rtcArmed.existsSync(), isFalse);
    expect(pc.days.pulls, 0);
  });
}
