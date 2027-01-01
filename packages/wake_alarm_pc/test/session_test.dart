import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';
import 'package:wake_alarm_pc/src/day/session_refresh.dart';
import 'package:wake_alarm_pc/src/day/workday_penalty.dart';
import 'package:wake_alarm_pc/src/strip/session_strip.dart';
import 'package:wake_alarm_pc/src/strip/status_bar.dart';
import 'package:wake_alarm_pc/src/sync/phone_store.dart';

import 'fakes.dart';

const _today = '2026-12-17';

class _Refusing extends FakePhone {
  new(WakeHome home) : super(home, null);

  @override
  Future<Never> fetch({bool offline = false, bool throwRefused = false}) {
    asked++;
    throw const SignInRefused('HTTP 400');
  }
}

void main() {
  late FakePc pc;
  setUp(() {
    pc = FakePc(DateTime(2026, 12, 17, 7, 20));
    addTearDown(pc.remove);
  });

  void session(String outcome, {List<String> passed = const []}) {
    final morning = {
      'date': _today,
      'started_at': '${_today}T07:03:00.000',
      'updated_at': '${_today}T07:19:00.000',
      'outcome': outcome,
      'energy': 3,
      'weight_kg': 71.5,
      'passed': {
        for (final leg in passed) leg: {'at': '${_today}T07:10:00.000'},
      },
    };
    // The phone moves a morning that ended to the list.
    pc.phone.logs = phoneWith(
      pc.now,
      fields: outcome == 'active'
          ? {'current_session': morning}
          : {
              'morning_sessions': [morning],
              'current_session': <String, Object?>{},
            },
    );
  }

  Map<String, Object?> written() =>
      jsonDecode(pc.home.morningSession.readAsStringSync())
          as Map<String, Object?>;

  group('the morning', () {
    test('that goes on is free until 90 minutes after its start', () async {
      session('active', passed: ['bathroomIn']);
      final (code, said) = await pc.run(['session', '--refresh']);
      expect(code, 0);
      expect(written(), containsPair('outcome', 'in_progress'));
      expect(written()['exempt_until'], startsWith('${_today}T08:33:00'));
      expect(written()['next_step'], contains('Shower'));
      expect(pc.home.integrity.verify(written()), isTrue);
      expect(said, contains('exempt until'));
      expect((await pc.run(['session', '--show'])).$1, 0);
    });

    test('that is done is free until 11:00', () async {
      session('completed');
      await pc.run(['session', '--refresh']);
      expect(written()['exempt_until'], startsWith('${_today}T11:00:00'));
      expect(pc.home.workdayPenalty.existsSync(), isFalse);
    });

    test('that failed costs a penalty, once', () async {
      session('failed');
      await pc.run(['session', '--refresh']);
      await pc.run(['session', '--refresh']);
      expect(written().containsKey('exempt_until'), isFalse);
      final penalty = jsonDecode(
        pc.home.workdayPenalty.readAsStringSync(),
      ) as Map<String, Object?>;
      expect(penalty, containsPair('penalty_date', '2026-12-18'));
      expect(penalty, containsPair('issued_date', _today));
      expect(pc.home.integrity.verify(penalty), isTrue);
      expect(pc.events, ['penalty_written']);
    });

    test('that never began costs one 15 minutes after the alarm', () async {
      pc.now = DateTime(2026, 12, 17, 7, 14);
      await pc.run(['session', '--refresh']);
      expect(written(), containsPair('outcome', 'none'));
      expect(pc.home.workdayPenalty.existsSync(), isFalse);
      pc.now = DateTime(2026, 12, 17, 7, 15);
      await pc.run(['session', '--refresh']);
      expect(pc.home.workdayPenalty.existsSync(), isTrue);
    });

    test('costs nothing on a day off or a Friday', () async {
      session('failed');
      for (final days in [pc.days.sickDays, pc.days.freeDays]) {
        days.add(_today);
        await pc.run(['session', '--refresh']);
        expect(pc.home.workdayPenalty.existsSync(), isFalse);
        days.clear();
      }
      pc.now = DateTime(2026, 12, 18, 7, 20);
      await pc.run(['session', '--refresh']);
      expect(pc.home.workdayPenalty.existsSync(), isFalse);
    });

    test('of a sick day gets its penalty back later', () async {
      session('failed');
      await pc.run(['session', '--refresh']);
      pc.days.sickDays.add(_today);
      final penalty = WorkdayPenalty(pc.home, pc.days);
      expect(await penalty.cancelForSickDay(), isTrue);
      expect(pc.home.workdayPenalty.existsSync(), isFalse);
      expect(pc.events.last, 'penalty_cancelled');
    });

    test('that someone changed does not count', () async {
      session('active');
      await pc.run(['session', '--refresh']);
      final changed = {...written(), 'outcome': 'completed'};
      pc.home.morningSession.writeAsStringSync(jsonEncode(changed));
      expect(await pc.run(['session', '--show']), (
        1,
        'no verified morning session',
      ));
    });
  });

  group('a refresh without the phone', () {
    SessionRefresh refresh(FakePhone phone) => SessionRefresh(
      pc.home,
      phone: phone,
      penalty: WorkdayPenalty(pc.home, pc.days),
      sleep: (time) async => pc.now = pc.now.add(time),
      clock: () => pc.now.difference(DateTime(2026)),
    );

    test('tries for 150 s and writes nothing', () async {
      final phone = FakePhone(pc.home, null);
      expect(await refresh(phone).refresh(), isNull);
      expect(phone.asked, 31);
      expect(pc.home.morningSession.existsSync(), isFalse);
    });

    test('gives up at once when the login is refused', () async {
      final phone = _Refusing(pc.home);
      expect(await refresh(phone).refresh(), isNull);
      expect(phone.asked, 1);
    });
  });

  group('the reminder', () {
    final ran = <String>[];
    late Directory processes;
    late List<int> redrawn;

    void process(int pid, String name, {int uid = 1000}) {
      Directory('${processes.path}/$pid').createSync(recursive: true);
      File('${processes.path}/$pid/comm').writeAsStringSync('$name\n');
      File('${processes.path}/$pid/status')
          .writeAsStringSync('Name:\t$name\nUid:\t$uid\t$uid\n');
    }

    setUp(() {
      ran.clear();
      redrawn = [];
      processes = Directory('${pc.folder.path}/proc')..createSync();
      File('${pc.folder.path}/.config/i3blocks/morning_session.sh')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('');
      process(7, 'zsh');
      process(8, 'i3blocks', uid: 5);
    });

    StatusBar bar() => StatusBar(
      home: pc.folder.path,
      runtime: '${pc.folder.path}/run',
      processes: processes,
      uid: 1000,
      redraw: redrawn.add,
    );

    Future<void> show(void Function(StatusBar bar) second) async {
      final one = bar();
      await SessionStrip(
        pc.home,
        one,
        run: (program, arguments) async {
          ran.add('$program ${arguments.join(' ')}');
          return 0;
        },
        sleep: (time) async {
          pc.now = pc.now.add(time);
          second(one);
        },
      ).show();
    }

    test('stands in the bar until the morning is done', () async {
      process(9, 'i3blocks');
      session('active', passed: ['bathroomIn']);
      await pc.run(['session', '--refresh']);
      final seen = <String>{};
      var seconds = 0;
      await show((bar) {
        seconds++;
        seen.add(bar.file.readAsStringSync());
        if (seconds == 65) {
          final done = {...written(), 'outcome': 'completed'}..remove('hmac');
          done['hmac'] = pc.home.integrity.sign(done);
          pc.home.morningSession.writeAsStringSync(jsonEncode(done));
        }
      });
      expect(seen, {'● ◉ ○ ○ ◷ 08:33\n'});
      expect(bar().file.existsSync(), isFalse);
      expect(redrawn, [9, 9]);
      expect(ran, [
        'systemctl --user start --no-block wake-alarm-session.service',
        'systemctl --user start --no-block wake-alarm-session.service',
      ]);
    });

    test(
      'is a message on a PC without a bar, and ends with the time',
      () async {
        session('active');
        await pc.run(['session', '--refresh']);
        pc.now = DateTime(2026, 12, 17, 8, 32, 50);
        await show((_) {});
        expect(pc.now, DateTime(2026, 12, 17, 8, 33));
        expect(ran.single, startsWith('notify-send'));
        expect(ran.single, endsWith('◉ ○ ○ ○ ◷ 08:33'));
      },
    );

    test('is not there without a morning', () async {
      await show((_) => fail('it must not wait'));
      expect(ran, isEmpty);
    });
  });
}
