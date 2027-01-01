import 'dart:io';

import 'package:test/test.dart';

import 'fakes.dart';

const _start = 'systemctl --user start morning-routine.service';
const _latch = 'sudo -n /usr/local/lib/wake-alarm/seven_latch.sh';

void main() {
  late FakePc pc;
  void at(int hour, int minute, [int second = 0]) {
    pc = FakePc(DateTime(2026, 12, 17, hour, minute, second));
    pc.sevenFrom.writeAsStringSync('2026-12-01');
    addTearDown(pc.remove);
  }

  Future<void> tick() async => expect(await pc.run(['trigger']), (0, ''));

  group('the routine starts', () {
    for (final (hour, minute) in [(7, 0), (7, 1), (7, 59)]) {
      test('at $hour:$minute for an alarm at 07:00', () async {
        at(hour, minute);
        await tick();
        expect(pc.commands.lines, [_start]);
      });
    }

    test('only once a day', () async {
      at(7, 0);
      await tick();
      pc.now = pc.now.add(const Duration(minutes: 1));
      await tick();
      expect(pc.commands.lines, [_start]);
    });

    test('again the next day', () async {
      at(7, 0);
      await tick();
      pc.now = DateTime(2026, 12, 18, 7);
      await tick();
      expect(pc.commands.lines, [_start, _start]);
    });

    test('again in a minute when systemd refused', () async {
      at(7, 0);
      pc.commands.broken.add('morning-routine');
      await tick();
      expect(pc.home.wakeState.existsSync(), isFalse);
      pc.commands.broken.clear();
      pc.now = pc.now.add(const Duration(minutes: 1));
      await tick();
      expect(pc.commands.lines, [_start, _start]);
    });

    test('although someone forged that it did', () async {
      at(7, 0);
      pc.home.wakeState.writeAsStringSync(
        '{"date": "2026-12-17", "fired_at": "x", "hmac": "no"}',
      );
      await tick();
      expect(pc.commands.lines, [_start]);
    });

    test('at 08:00 when nothing is known of the phone', () async {
      at(8, 0);
      pc.phone.logs = null;
      await tick();
      expect(pc.commands.lines, [_start]);
    });

    test('at 08:00 when the phone says later', () async {
      at(8, 0);
      pc.phone.logs = phoneWith(pc.now, alarm: (9, 45));
      await tick();
      expect(pc.commands.lines, [_start]);
    });
  });

  group('nothing starts', () {
    for (final (hour, minute, second) in [(6, 59, 59), (8, 0, 0)]) {
      test('at $hour:$minute:$second for an alarm at 07:00', () async {
        at(hour, minute, second);
        await tick();
        expect(pc.commands.lines, isEmpty);
      });
    }

    test('on a free day', () async {
      at(7, 0);
      pc.days.freeDays.add('2026-12-17');
      await tick();
      expect(pc.commands.lines, isEmpty);
    });

    test('on a sick day', () async {
      at(7, 0);
      pc.days.sickDays.add('2026-12-17');
      await tick();
      expect(pc.commands.lines, isEmpty);
    });

    test('in a dry run, which says what it would do', () async {
      at(7, 0);
      final (code, said) = await pc.run(['trigger', '--dry-run']);
      expect(code, 0);
      expect(said, startsWith('2026-12-17 07:00 — WOULD FIRE: alarm 07:00'));
      expect(pc.commands.lines, isEmpty);
    });
  });

  group('22:00 is set', () {
    test('when the phone first reaches 07:00', () async {
      at(5, 0);
      pc.sevenFrom.deleteSync();
      await tick();
      expect(pc.commands.lines, [_latch]);
    });

    test('not for 07:01, and not without the phone', () async {
      at(5, 0);
      pc.sevenFrom.deleteSync();
      pc.phone.logs = phoneWith(pc.now, alarm: (7, 1));
      await tick();
      File(pc.home.alarmCache.path).deleteSync();
      pc.phone.logs = null;
      await tick();
      expect(pc.commands.lines, isEmpty);
    });
  });
}
