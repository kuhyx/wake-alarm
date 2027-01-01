import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:test/test.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';
import 'package:wake_alarm_pc/src/base/wake_log.dart';
import 'package:wake_alarm_pc/src/day/session_rules.dart';
import 'package:wake_alarm_pc/src/phone/alarm_time.dart';
import 'package:wake_alarm_pc/src/phone/away_place.dart';
import 'package:wake_alarm_pc/src/phone/morning_facts.dart';
import 'package:wake_alarm_pc/src/phone/phone_log.dart';
import 'package:wake_alarm_pc/src/phone/phone_view.dart';
import 'package:wake_alarm_pc/src/phone/session_record.dart';

import 'python_twin.dart';
import 'twin_home.dart';

const _today = '2026-12-18';
const _seed = 20261218;

/// Makes the logs of some phones; now and then a value is broken.
class _Phones {
  final Random _random = Random(_seed);

  T _one<T>(List<T> values) => values[_random.nextInt(values.length)];

  Object? _odd(Object? good) => _random.nextInt(12) == 0
      ? _one([null, true, 7, 7.5, 'x', '', <Object?>[], <String, Object?>{}])
      : good;

  String _two(int number) => '$number'.padLeft(2, '0');

  String _day() => _one([_today, _today, '2026-12-17', '2026-12-16']);

  String _at([String? day]) =>
      '${day ?? _day()}T${_two(5 + _random.nextInt(8))}'
      ':${_two(_random.nextInt(60))}:${_two(_random.nextInt(60))}'
      '${_one(['', '', '.123', '.123456'])}';

  String _stamp() => _random.nextInt(15) == 0
      ? _one(['', 'x', 'Z', '2026-99-01T00:00:00.000Z-0000-a'])
      : '${_day()}T0${_random.nextInt(3)}:00:00.000Z'
            '-000${_random.nextInt(2)}-dev';

  Map<String, Object?> _session() => {
    'date': _odd(_day()),
    'started_at': _odd(_at(_today)),
    'outcome': _odd(_one(['active', 'completed', 'failed'])),
    'updated_at': _odd(_at(_today)),
    'energy': _odd(_random.nextInt(6)),
    'weight_kg': _odd(_one([72, 71.5])),
    're_rings': _odd(_random.nextInt(3)),
    'passed': _odd({
      for (final leg in [...sessionLegs.keys, 'other'])
        if (_random.nextBool()) leg: _odd({'at': _odd(_at())}),
    }),
  };

  Map<String, Object?> _event() {
    final kind = _one(['bypass', 'dismissed', 'away', 'notifications', 'rang']);
    return {
      'at': _odd(_at()),
      'kind': _odd(kind),
      'data': _odd({
        'date': _odd(_day()),
        if (_random.nextInt(3) == 0) 'ring': _odd(_random.nextBool()),
        if (kind == 'notifications') 'enabled': _odd(_random.nextBool()),
        'detail': _odd(
          _one([
            '266 km from home',
            'at 900 m from home now',
            '25 km from home',
            'on X, not the home Wi-Fi',
          ]),
        ),
      }),
    };
  }

  List<Object?> _list(Object? Function() one) => [
    for (var i = _random.nextInt(7); i > 0; i--) _odd(one()),
  ];

  Published phone() {
    final device = _one(['phone', 'b2c', 'a1', 'focus-owner', "o'k"]);
    if (_random.nextInt(15) == 0) return (device, _one(['', '[]', '{', '{}']));
    final fields = <String, Object?>{
      'alarm_hour': _one([5, 6, 7, 7, 8, 24, -1]),
      'alarm_minute': _one([0, 15, 59, 60]),
      'ring_started': {'date': _odd(_day()), 'at': _at()},
      'stick_state': {
        'streak': _odd(_random.nextInt(4) - 1),
        'locked_through': _odd(_day()),
        'last_miss': _odd(_day()),
      },
      'phone_events': _list(_event),
      'morning_sessions': _list(_session),
      'current_session': _session(),
      'latest_weight_kg': {'date': _odd(_day()), 'kg': _odd(71.5)},
      'latest_energy': {
        'date': _odd(_day()),
        'level': _odd(_random.nextInt(7)),
      },
    }..removeWhere((_, _) => _random.nextInt(8) == 0);
    return (
      device,
      jsonEncode({
        'alarm': _odd({
          'fields': _odd({
            for (final MapEntry(:key, :value) in fields.entries)
              key: _odd([_odd(value), _odd(_stamp())]),
          }),
        }),
      }),
    );
  }

  List<Published> phones() => {
    for (var i = _random.nextInt(4); i > 0; i--)
      if (phone() case final one) one.$1: one,
  }.values.toList();
}

Object? _dartAnswer(List<Published> published) {
  final log = WakeLog.stderrOnly(() => friday, journal: (_) {});
  final logs = phoneLogsOf(published, log);
  final view = PhoneView.of(logs);
  final session = newestSession(logs);
  final alarm = newestAlarm(published, log);
  final far = isFar(view.events, _today);
  final up = view.upAwayAt(_today);
  double? seconds(DateTime? at) => at == null ? null : secondsOf(at);
  return {
    'alarm': alarm == null ? null : [alarm.hour, alarm.minute, alarm.setAt],
    'ring': view.ringDay,
    'stick': switch (view.stick) {
      null => null,
      final stick => [stick.streak, stick.lockedThrough, stick.lastMiss],
    },
    'events': [
      for (final event in view.events) [event.at, event.kind, event.data],
    ],
    'push': view.lastPush,
    'bypass': seconds(view.bypassOn(_today)),
    'away': view.awayOn(_today),
    'up': seconds(up),
    'off': seconds(view.notificationsOffSince(_today)),
    'km': kmFromHome(view.events, _today),
    'weight': newestWeight(logs),
    'energy': newestEnergy(logs),
    'entry': sessionEntry(
      session?.date == _today ? session : null,
      log,
      today: _today,
      refreshedAt: 1.5,
      alarm: alarm == null ? null : (alarm.hour, alarm.minute),
      upAwayAt: up,
      far: far,
    ),
    'session': session?.date,
  };
}

const _python =
    '''
from wake_alarm import _alarm_payload as ap, _enforcement_payload as ep
from wake_alarm import _session_payload as sp, _session_policy as po
from wake_alarm import _away_place as pl, _weight as w, _energy as e
logging.disable(logging.CRITICAL)
T = '$_today'
def secs(at): return None if at is None else at.timestamp()
def answer(published):
    published = [tuple(p) for p in published]
    v = ep.enforcement_view(published)
    s = sp.newest_session(published)
    a = ap.newest_alarm(published)
    up = v.dismissed_away_at(T)
    kg, en = w.newest_weight(published), e.newest_energy(published)
    st = v.stick_state
    return {
        'alarm': a and list(a),
        'ring': v.ring_started and v.ring_started.date,
        'stick': st and [st.streak, st.locked_through, st.last_miss],
        'events': [[x.at, x.kind, x.data] for x in v.phone_events],
        'push': v.last_push,
        'bypass': secs(v.bypass_on(T)),
        'away': v.away_on(T),
        'up': secs(up),
        'off': secs(v.notifications_off_since(T)),
        'km': pl.km_from_home(v.phone_events, T),
        'weight': kg and {'date': kg.date, 'kg': kg.kg},
        'energy': en and {'date': en.date, 'level': en.level},
        'entry': po.to_entry(s if s and s.date == T else None, today=T,
            refreshed_at=1.5, alarm=a and a[:2], up_away_at=up,
            far=pl.is_far(v.phone_events, T)),
        'session': s and s.date,
    }
cases = json.load(open(HOME + '/cases.json'))
print(json.dumps([answer(c) for c in cases]))
''';

void main() {
  test('both read the same out of 1500 sets of phone logs', () {
    final folder = Directory.systemTemp.createTempSync('wake_phone');
    addTearDown(() => folder.deleteSync(recursive: true));
    final home = twinHome(folder);
    final phones = _Phones();
    final cases = [for (var i = 0; i < 1500; i++) phones.phones()];
    File('${folder.path}/cases.json').writeAsStringSync(
      jsonEncode([
        for (final one in cases)
          [
            for (final (d, t) in one) [d, t],
          ],
      ]),
    );
    final twin =
        runPython(
              folder.path,
              "${twinSetup(home)}\nHOME = '${folder.path}'\n$_python",
              now: secondsOf(friday),
            )!
            as List<Object?>;
    final got = <String, int>{};
    for (final (at, one) in cases.indexed) {
      final mine = jsonDecode(jsonEncode(_dartAnswer(one)));
      expect(mine, twin[at], reason: 'case $at: $one');
      for (final MapEntry(:key, :value) in (mine as Map).entries) {
        if (value != null && value != false) {
          got.update('$key', (count) => count + 1, ifAbsent: () => 1);
        }
      }
    }
    // Each answer must have come up, or the cases prove nothing.
    for (final name in ['alarm', 'bypass', 'up', 'off', 'km', 'session']) {
      expect(got[name] ?? 0, greaterThan(20), reason: name);
    }
  });

  test('the names of the steps are those of the shared fixture', () {
    final fixture = jsonDecode(
      File('${repoRoot.path}/wake_alarm/tests/fixtures/session_legs.json')
          .readAsStringSync(),
    );
    expect(jsonEncode(fixture), contains('bathroomIn'));
    for (final MapEntry(:key, :value) in sessionLegs.entries) {
      expect('$fixture', allOf(contains(key), contains(value)));
    }
  });
}
