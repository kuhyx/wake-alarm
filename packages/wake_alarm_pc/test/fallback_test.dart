import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:wake_alarm_pc/src/fallback/evening_ring.dart';
import 'package:wake_alarm_pc/src/fallback/morning_ring.dart';
import 'package:wake_alarm_pc/src/fallback/ring_desk.dart';
import 'package:wake_alarm_pc/src/fallback/ring_latch.dart';
import 'package:wake_alarm_pc/src/ring/ring_loop.dart';
import 'package:wake_alarm_pc/src/sync/alarm_source.dart';

import 'fakes.dart';

const _today = '2026-12-17';
const _unmute = 'wpctl set-mute @DEFAULT_AUDIO_SINK@ 0';
const _monitors =
    '/usr/local/lib/wake-alarm/ring_alsa.sh --monitors /rise.wav /loop.wav';
const _alsaOn = 'sudo -n systemctl start wake-alarm-ring-alsa.service';
const _alsaOff = 'sudo -n systemctl stop wake-alarm-ring-alsa.service';
const _probe = 'sudo -n systemctl start wake-alarm-ring-probe.service';

Map<String, Object?> _session(String date, String start) => {
  'current_session': {
    'date': date,
    'started_at': '${date}T$start',
    'outcome': 'active',
    'updated_at': '${date}T$start',
    'passed': <String, Object?>{},
  },
};

Map<String, Object?> _events(List<Map<String, Object?>> events) => {
  'phone_events': events,
};

void main() {
  late FakePc pc;
  // Called each time the ring sleeps its second.
  late void Function() second;

  void at(int hour, int minute, {int day = 17}) {
    pc = FakePc(DateTime(2026, 12, day, hour, minute));
    second = () {};
    // The check of the monitors has a test of its own.
    File('${pc.home.state.path}/ring_probe_done')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('x');
    addTearDown(pc.remove);
  }

  // A ring of minutes takes no time here: each sleep moves the clock.
  RingDesk desk() => RingDesk(
    pc.home,
    RingLoop(
      pc.commands,
      pc.home.log,
      uid: '1000',
      ended: () => pc.ended.future,
      sleep: (time) async {
        pc.now = pc.now.add(time);
        second();
      },
      clock: () => pc.now.difference(DateTime(2026)),
    ),
    () => (rise: File('/rise.wav'), loop: File('/loop.wav')),
  );

  Future<String> morning() async => (await MorningRing(
    pc.home,
    AlarmSource(pc.phone),
    pc.days,
    desk(),
  ).tick(pc.now)).reason;

  Future<String> evening() async =>
      (await EveningRing(pc.home, pc.phone, pc.days, desk()).tick(pc.now))
          .reason;

  RingRecord? record([String day = _today]) =>
      RingLatch(pc.home, pc.home.fallbackRing).of(day);

  bool rang() => pc.events.contains('ring_backend');

  void expectSilence() {
    final lines = pc.commands.lines;
    expect(
      lines.where((line) => line.startsWith('stop pw-play')).length,
      lines.where((line) => line.startsWith(_unmute)).length,
    );
    expect(
      lines.where((line) => line == _alsaOff).length,
      lines.where((line) => line == _alsaOn).length,
    );
  }

  group('the morning rings', () {
    test('2 minutes after a silent phone, until the session starts', () async {
      at(7, 2);
      second = () {
        if (pc.now.minute == 5) {
          pc.phone.logs = phoneWith(
            pc.now,
            fields: _session(_today, '07:04:50.000'),
          );
        }
      };
      expect(await morning(), 'phone_silent');
      expect(record()!.stopReason, 'session_started');
      expect(pc.now, DateTime(2026, 12, 17, 7, 5));
      expect(pc.events, [
        'fallback_tick',
        'fallback_ring_start',
        'ring_backend',
        'fallback_ring_stop',
      ]);
      expectSilence();

      pc.commands.lines.clear();
      expect(await morning(), 'session_started');
      expect(pc.commands.lines, isEmpty);
    });

    test('for 30 minutes at most, and then not again', () async {
      at(7, 2);
      await morning();
      expect(record()!.stopReason, 'cap');
      expect(pc.now, DateTime(2026, 12, 17, 7, 32));
      expect(await morning(), 'cap');
      expectSilence();
    });

    test('without an answer of Firebase', () async {
      at(8, 2);
      pc.phone.logs = null;
      expect(await morning(), 'phone_silent');
      expect(pc.fieldsOf('fallback_tick')['reachable'], isFalse);
    });

    test('15 minutes after a phone that rang, without a session', () async {
      at(7, 15);
      pc.phone.logs = phoneWith(
        pc.now,
        fields: {
          'ring_started': {'date': _today, 'at': '${_today}T07:00:00'},
        },
      );
      expect(await morning(), 'no_session');
    });

    test('on after the program was ended', () async {
      at(7, 2);
      second = () {
        if (pc.now.minute == 10 && !pc.ended.isCompleted) pc.ended.complete();
      };
      await morning();
      expect(record()!.stopReason, terminated);
      expectSilence();
      second = () {};
      expect(await morning(), 'phone_silent');
      expect(pc.fieldsOf('fallback_ring_start')['resumed'], isTrue);
      expect(record()!.startedAt, startsWith('${_today}T07:02'));
    });

    test('for 30 minutes at each bypass, also after the morning', () async {
      at(10, 0);
      pc.phone.logs = phoneWith(
        pc.now,
        fields: _events([
          phoneEvent('${_today}T09:55:00', 'bypass', {'date': _today}),
        ]),
      );
      expect(await morning(), 'bypass');
      expect(pc.now, DateTime(2026, 12, 17, 10, 25));
      expect(pc.fieldsOf('fallback_ring_stop')['stop_reason'], 'cap');
      expect(record(), isNull);
      expectSilence();
    });

    test('until the bypass is dismissed', () async {
      at(10, 0);
      final bypass = phoneEvent('${_today}T09:55:00', 'bypass', {
        'date': _today,
      });
      pc.phone.logs = phoneWith(pc.now, fields: _events([bypass]));
      second = () {
        if (pc.now.minute == 2) {
          pc.phone.logs = phoneWith(
            pc.now,
            fields: _events([
              bypass,
              phoneEvent('${_today}T10:01:30', 'dismissed'),
            ]),
          );
        } else if (pc.now.minute == 1) {
          // No network is no reason to stop.
          pc.phone.logs = null;
        }
      };
      await morning();
      expect(
        pc.fieldsOf('fallback_ring_stop')['stop_reason'],
        'bypass_cleared',
      );
      expect(pc.now.minute, 2);
    });
  });

  group('the morning is quiet', () {
    for (final (hour, minute, why) in [
      (6, 54, 'outside_window'),
      (7, 0, 'waiting'),
      (7, 45, 'outside_window'),
      (11, 30, 'outside_window'),
    ]) {
      test('at $hour:$minute: $why', () async {
        at(hour, minute);
        expect(await morning(), why);
        expect(rang(), isFalse);
      });
    }

    test('on a day off or away from home', () async {
      at(7, 20);
      pc.phone.logs = phoneWith(
        pc.now,
        fields: _events([
          phoneEvent('${_today}T06:00:00', 'away', {'date': _today}),
        ]),
      );
      expect(await morning(), 'away');
      pc.days.sickDays.add(_today);
      expect(await morning(), 'sick_day');
      pc.days.freeDays.add(_today);
      expect(await morning(), 'free_day');
      expect(rang(), isFalse);
    });

    test('once the session started, also without the network', () async {
      at(7, 20);
      pc.phone.logs = phoneWith(
        pc.now,
        fields: _session(_today, '07:03:00.000'),
      );
      expect(await morning(), 'session_started');
      pc.phone.logs = null;
      pc.now = pc.now.add(const Duration(minutes: 1));
      expect(await morning(), 'session_started');
      expect(rang(), isFalse);
    });

    test('and closes a ring that was left open', () async {
      at(7, 50);
      RingLatch(
        pc.home,
        pc.home.fallbackRing,
      ).begin(null, DateTime(2026, 12, 17, 7, 19), 'phone_silent');
      expect(await morning(), 'cap');
      expect(record()!.stopReason, 'cap');
      expect(pc.events.last, 'fallback_ring_stop');
    });
  });

  group('the sound comes from', () {
    test('PipeWire and the monitors when he sits at the PC', () async {
      at(7, 2);
      await morning();
      expect(
        pc.commands.lines,
        containsAllInOrder([
          _unmute,
          'wpctl set-volume @DEFAULT_AUDIO_SINK@ 1.0',
          'pw-play --volume 1.0 /rise.wav',
          _monitors,
          'stop ring_alsa.sh',
          'stop pw-play',
        ]),
      );
      expect(pc.commands.lines, isNot(contains(_alsaOn)));
    });

    for (final (why, broken) in [
      ('nobody sits there', null),
      ('the volume cannot be set', 'set-volume'),
      ('pw-play cannot start', 'pw-play'),
    ]) {
      test('ALSA when $why', () async {
        at(7, 2);
        if (broken == null) pc.commands.session = false;
        if (broken != null) pc.commands.broken.add(broken);
        await morning();
        expect(pc.commands.lines, contains(_alsaOn));
        expect(pc.commands.lines.last, _alsaOff);
        expect(record()!.stopReason, 'cap');
      });
    }

    test('ALSA when pw-play dies', () async {
      at(7, 2);
      pc.commands.ends = 1;
      await morning();
      expect(pc.commands.lines, containsAllInOrder(['stop pw-play', _alsaOn]));
      expect(pc.commands.lines.last, _alsaOff);
      expect(record()!.stopReason, 'cap');
    });

    test('the second file once the first has ended', () async {
      at(7, 2);
      pc.commands.ends = 0;
      await morning();
      expect(
        pc.commands.lines,
        containsAllInOrder([
          'pw-play --volume 1.0 /rise.wav',
          'pw-play --volume 1.0 /loop.wav',
        ]),
      );
    });

    test('nowhere: the next minute tries again', () async {
      at(7, 2);
      pc.commands
        ..session = false
        ..broken.add('ring-alsa');
      await morning();
      expect(record()!.stopReason, backendFailed);
      pc.now = pc.now.add(const Duration(minutes: 1));
      pc.commands.broken.clear();
      expect(await morning(), 'phone_silent');
      expect(record()!.stopReason, 'cap');
    });
  });

  group('the check of the monitors', () {
    setUp(() {
      at(6, 56);
      File('${pc.home.state.path}/ring_probe_done').deleteSync();
    });

    test('waits for a morning without anyone at the PC', () async {
      await morning();
      expect(pc.commands.lines, isNot(contains(_probe)));
      pc.commands.session = false;
      await morning();
      await morning();
      expect(pc.commands.lines.where((line) => line == _probe), hasLength(1));
    });

    test('runs again when it failed', () async {
      pc.commands
        ..session = false
        ..broken.add('ring-probe');
      await morning();
      await morning();
      expect(pc.commands.lines.where((line) => line == _probe), hasLength(2));
    });
  });

  group('the evening', () {
    void notifications({required bool enabled, String clock = '20:30:00'}) {
      pc.phone.logs = phoneWith(
        pc.now,
        fields: _events([
          phoneEvent('${_today}T$clock', 'notifications', {'enabled': enabled}),
        ]),
      );
    }

    test('rings until the notifications are on again', () async {
      at(21, 5);
      notifications(enabled: false);
      second = () {
        if (pc.now.minute == 6) pc.phone.logs = null;
        if (pc.now.minute == 7) notifications(enabled: true, clock: '21:07:00');
      };
      expect(await evening(), 'notifications_off');
      expect(pc.now.minute, 7);
      expect(
        pc.fieldsOf('evening_ring_stop')['stop_reason'],
        'notifications_on',
      );
      expectSilence();
    });

    test('rings for 30 minutes at most', () async {
      at(21, 5);
      notifications(enabled: false);
      await evening();
      expect(pc.now.minute, 35);
      expect(await evening(), 'cap');
    });

    test('is quiet when all is well, unknown, or tomorrow is off', () async {
      at(21, 5);
      notifications(enabled: true);
      expect(await evening(), 'notifications_on');
      pc.phone.logs = null;
      expect(await evening(), 'firebase_unreachable');
      notifications(enabled: false);
      pc.days.sickDays.add('2026-12-18');
      expect(await evening(), 'sick_tomorrow');
      pc.days.freeDays.add('2026-12-18');
      expect(await evening(), 'free_tomorrow');
      expect(rang(), isFalse);
    });
  });

  group('the command line', () {
    test('says what it would do, and changes nothing', () async {
      at(7, 20);
      final (code, said) = await pc.run(['fallback', '--dry-run']);
      expect(code, 0);
      expect(said, startsWith('2026-12-17 07:20 — WOULD RING: phone_silent'));
      expect(pc.commands.lines, isEmpty);
      expect(pc.home.fallbackRing.existsSync(), isFalse);
      expect(pc.days.pulls, 0);
    });

    test('takes another time and the logs from a file', () async {
      at(12, 0);
      final file = File('${pc.folder.path}/logs.json')
        ..writeAsStringSync(
          jsonEncode([
            for (final (device, text) in phoneWith(
              pc.now,
              fields: _session(_today, '07:03:00.000'),
            ))
              [device, jsonDecode(text)],
          ]),
        );
      final (_, said) = await pc.run([
        'fallback', '--dry-run', '--published', file.path, //
        '--at', '${_today}T07:20',
      ]);
      expect(said, startsWith('2026-12-17 07:20 — quiet: session_started'));
    });

    test('looks at the evening from 21:00 to 21:59', () async {
      at(21, 30);
      final (_, said) = await pc.run(['fallback', '--dry-run']);
      expect(said, contains('evening check'));
    });

    test('shows what is known', () async {
      at(7, 20);
      final (code, said) = await pc.run(['fallback', '--show']);
      expect(code, 0);
      expect(said, contains('A=07:00'));
    });

    for (final words in [
      <String>[],
      ['--tick', '--show'],
      ['--show', '--at', '${_today}T07:20'],
      ['--dry-run', '--at', 'x'],
      ['--tick', '--published', '/x'],
      ['--dry-run', '--published', '/does/not/exist'],
      ['--tick', 'more'],
    ]) {
      test('refuses $words', () async {
        at(7, 20);
        expect((await pc.run(['fallback', ...words])).$1, 2);
        expect(pc.commands.lines, isEmpty);
      });
    }
  });

  group('the ring of root', () {
    test('plays until it is ended', () async {
      at(7, 20);
      pc.ended.complete();
      final (code, _) = await pc.run(['ring', '/a.wav', '/b.wav']);
      expect(code, 0);
      expect(pc.commands.lines, contains('pw-play --volume 1.0 /a.wav'));
      expect(pc.commands.lines.last, 'stop pw-play');
    });

    test('gives an error when it cannot play', () async {
      at(7, 20);
      pc.commands.broken.add('set-mute');
      expect((await pc.run(['ring', '/a.wav', '/b.wav'])).$1, 1);
      pc.commands.broken.clear();
      pc.commands.ends = 1;
      expect((await pc.run(['ring', '/a.wav', '/b.wav'])).$1, 1);
      expect((await pc.run(['ring', '/a.wav'])).$1, 2);
    });
  });
}
