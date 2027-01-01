import 'dart:io';

import 'package:test/test.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';

import 'fakes.dart';

const _today = '2026-12-17';

void main() {
  late FakePc pc;
  setUp(() {
    pc = FakePc(DateTime(2026, 12, 17, 11, 5));
    addTearDown(pc.remove);
  });

  // The morning of the PC, as its own jobs write it down.
  Future<void> morning() async {
    pc
      ..now = DateTime(2026, 12, 16, 21)
      ..commands.session = false;
    await pc.run(['rtc', '--arm']);
    pc.now = DateTime(2026, 12, 17, 6, 55);
    await pc.run(['fallback', '--tick']);
    final boot = DateTime(2026, 12, 17, 6, 50, 30).microsecondsSinceEpoch;
    pc.reads['--list-boots'] = '[{"first_entry": $boot}]';
    pc.now = DateTime(2026, 12, 17, 11, 5);
  }

  List<Map<String, Object?>> phoneEvents() => [
    phoneEvent('${_today}T07:00:01', 'alarm_fired', {'reason': 'daily'}),
  ];

  Future<String> report() async => (await pc.run(['audit', '--stdout'])).$2;

  test('a good morning has no flags', () async {
    await morning();
    pc.phone.logs = phoneWith(pc.now, fields: {'phone_events': phoneEvents()});
    final text = await report();
    expect(text, startsWith('# Wake audit 2026-12-17 (Thu, stick day)'));
    expect(text, isNot(contains('MISMATCH')));
    expect(text, contains('- [x] alarm known: 07:00 (PC fallback tick)'));
    expect(
      text,
      contains('- [x] RTC armed the night before: 2026-12-17T06:50'),
    );
    expect(text, contains('- [x] PC up by A: boot at 06:50:30'));
    expect(text, contains('- [x] something rang: phone'));
  });

  test('a morning where nothing worked has them all', () async {
    final text = await report();
    expect(text, contains('MISMATCH RTC armed the night before'));
    expect(text, contains('MISMATCH PC up by A'));
    expect(text, contains('MISMATCH something rang'));
  });

  test('a miss needs a penalty and a lockdown', () async {
    await morning();
    pc.phone.logs = phoneWith(
      pc.now,
      fields: {
        'phone_events': [
          ...phoneEvents(),
          phoneEvent('${_today}T09:00:00', 'stick_check', {
            'date': _today,
            'verdict': 'miss',
          }),
        ],
      },
    );
    final text = await report();
    expect(text, contains('MISMATCH penalty consistent'));
    expect(text, contains('MISMATCH lockdown consistent'));
  });

  test('a phone that cannot be read is said so', () async {
    pc.phone.logs = null;
    expect(await report(), contains('MISMATCH firebase: unreachable'));
  });

  group('the file', () {
    File file() => File('${pc.home.incidents.path}/$_today.md');

    test('is written once, unless it is forced', () async {
      expect((await pc.run(['audit'])).$1, 0);
      expect(file().readAsStringSync(), startsWith('# Wake audit'));
      expect(pc.events.last, 'audit_written');
      file().writeAsStringSync('notes of kuhy');
      await pc.run(['audit']);
      expect(file().readAsStringSync(), 'notes of kuhy');
      await pc.run(['audit', _today, '--force']);
      expect(file().readAsStringSync(), startsWith('# Wake audit'));
    });

    test(
      'is not written by a look, and not for a word that is no day',
      () async {
        await pc.run(['audit', '--dry-run']);
        expect(file().existsSync(), isFalse);
        expect((await pc.run(['audit', 'yesterday'])).$1, 2);
      },
    );
  });

  group('the small answers', () {
    test('weight and energy are JSON, or exit code 1', () async {
      expect(await pc.run(['weight']), (1, ''));
      expect(await pc.run(['energy']), (1, ''));
      pc.phone.logs = phoneWith(
        pc.now,
        fields: {
          'latest_weight_kg': {'date': _today, 'kg': 71.5},
          'latest_energy': {'date': _today, 'level': 3},
        },
      );
      expect((await pc.run(['weight'])).$2, contains('71.5'));
      expect((await pc.run(['energy'])).$2, contains('3'));
      pc.phone.logs = null;
      expect(await pc.run(['weight']), (1, ''));
    });

    test('the alarm of the phone', () async {
      expect(await pc.run(['sync']), (0, '07:00 (remote)'));
      expect(await pc.run(['sync']), (0, '07:00 (cache)'));
      expect(await pc.run(['sync', '--no-cache']), (0, '07:00 (remote)'));
    });

    test('how the PC goes down', () async {
      expect(await pc.run(['pc-wake-mode']), (0, 'hibernate'));
      final file = _made(pc.home);
      for (final (mode, used) in [
        ('poweroff', 'poweroff'),
        ('hibernate', 'hibernate'),
        ('x', 'hibernate'),
      ]) {
        file.writeAsStringSync('{"mode": "$mode"}');
        expect((await pc.run(['pc-wake-mode'])).$2, used);
      }
    });

    test('the two files of the sound', () async {
      final folder = '${pc.folder.path}/sound';
      final (code, said) = await pc.run(['ring-wav', '--write', folder]);
      expect(code, 0);
      final files = said.split('\n').map(File.new).toList();
      expect(files, hasLength(2));
      for (final file in files) {
        expect(String.fromCharCodes(file.readAsBytesSync().take(4)), 'RIFF');
      }
    });

    test('wrong words are an error', () async {
      for (final words in [
        ['nothing'],
        ['sync', 'more'],
        ['trigger', '--force'],
        ['session'],
        ['ring-wav'],
      ]) {
        expect((await pc.run(words)).$1, 2, reason: '$words');
      }
    });
  });
}

File _made(WakeHome home) => home.pcWake..parent.createSync(recursive: true);
