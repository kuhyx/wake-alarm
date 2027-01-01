import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:wake_alarm_pc/src/base/event_memory.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';
import 'package:wake_alarm_pc/src/trigger_latch.dart';

import 'python_twin.dart';
import 'twin_home.dart';

void main() {
  late Directory folder;
  late WakeHome home;
  final now = secondsOf(friday);

  setUp(() {
    folder = Directory.systemTemp.createTempSync('wake_base');
    home = twinHome(folder);
  });
  tearDown(() => folder.deleteSync(recursive: true));

  Object? python(String code) =>
      runPython(folder.path, '${twinSetup(home)}\n$code', now: now);

  group('the latch', () {
    const fired = '''
from wake_alarm import _state
print(json.dumps(_state.was_trigger_fired_today()))''';

    test('of Dart holds for Python, and has the same bytes', () {
      expect(TriggerLatch(home).firedToday, isFalse);
      expect(python(fired), isFalse);
      expect(TriggerLatch(home).save('2026-12-18T07:30:15+01:00'), isTrue);
      expect(python(fired), isTrue);
      final mine = home.wakeState.readAsStringSync();
      python(
        'from wake_alarm import _state\n'
        "_state.save_trigger_fired(fired_at='2026-12-18T07:30:15+01:00')",
      );
      expect(home.wakeState.readAsStringSync(), mine);
      expect(TriggerLatch(home).firedToday, isTrue);
    });

    test('of another day, without a sign or changed holds for none', () {
      final latch = TriggerLatch(home)..save('x');
      final good = home.wakeState.readAsStringSync();
      final next = friday.add(const Duration(days: 1));
      expect(TriggerLatch(twinHome(folder, now: next)).firedToday, isFalse);
      final body = jsonDecode(good) as Map<String, Object?>;
      for (final bad in [
        jsonEncode({...body, 'fired_at': 'y'}),
        jsonEncode({...body}..remove('hmac')),
        '{',
        '[]',
      ]) {
        home.wakeState.writeAsStringSync(bad);
        expect(latch.firedToday, isFalse, reason: bad);
        expect(python(fired), isFalse, reason: bad);
      }
    });
  });

  group('the log', () {
    List<Map<String, Object?>> lines() => [
      for (final line in File(
        '${home.state.path}/events.jsonl',
      ).readAsLinesSync())
        jsonDecode(line) as Map<String, Object?>,
    ];

    test('has the same lines and joins the runs of both', () {
      const note = '''
from wake_alarm._logging_setup import configure_logging
from wake_alarm import _events
import time
logging.Formatter.converter = lambda s, t: time.localtime(NOW)
configure_logging(component='test')
log = logging.getLogger('wake_alarm')
log.info('Zażółć 1', extra={'dedupe_key': 'k'})
log.info('Zażółć 2', extra={'dedupe_key': 'k'})
_events.emit('rang', 'why', at=None, n=1)
log.warning('bad', extra={'dedupe_key': 'k'})
''';
      python('NOW = $now\n$note');
      final twin = lines();
      File('${home.state.path}/events.jsonl').deleteSync();
      File('${home.state.path}/last_event.json').deleteSync();
      home.log
        ..info('Zażółć 1', onceAs: 'k')
        ..info('Zażółć 2', onceAs: 'k')
        ..event('rang', 'why', {'at': null, 'n': 1})
        ..warn('bad', onceAs: 'k');
      expect(lines(), twin);
      expect(twin, hasLength(3));
      expect(twin.last['suppressed_repeats'], 1);

      // The next run may be of the other version: it knows the last note.
      final repeat = note
          .replaceAll('log.info', '#')
          .replaceAll('_events.emit', '#');
      python('NOW = $now\n$repeat');
      expect(lines(), hasLength(3));
    });

    test('starts a new file at 5 MB and keeps five old ones', () {
      final file = File('${home.state.path}/events.jsonl')
        ..createSync(recursive: true);
      for (var number = 1; number <= 7; number++) {
        file.writeAsStringSync('$number${' ' * (5 * 1024 * 1024 - 2)}');
        home.log.info('new');
        expect(file.lengthSync(), lessThan(300));
        final old = File('${file.path}.1').openSync();
        expect(String.fromCharCode(old.readByteSync()), '$number');
        old.closeSync();
      }
      expect(File('${file.path}.5').existsSync(), isTrue);
      expect(File('${file.path}.6').existsSync(), isFalse);
    });

    test('that has no folder costs nothing but the file', () {
      File(home.state.path)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('');
      final journal = <String>[];
      twinHome(folder, journal: journal).log.info('hello');
      expect(journal.single, endsWith('wake_alarm INFO hello'));
      expect(journal.single, startsWith('2026-12-18 07:30:15,250 '));
    });
  });

  test('an event that did not change is logged once, by both', () {
    final memory = EventMemory(home);
    expect(memory.logChange('tick', 'a', 'm'), isTrue);
    expect(memory.logChange('tick', 'a', 'm'), isFalse);
    const change = '''
from wake_alarm import _events
print(json.dumps([_events.emit_on_change('tick', k, 'm') for k in 'ab']))''';
    expect(python(change), [false, true]);
    expect(memory.logChange('tick', 'b', 'm'), isFalse);
    final bytes = home.eventState.readAsStringSync();
    memory
      ..keep('other', 'x')
      ..keep('other', null);
    expect(home.eventState.readAsStringSync(), bytes);
  });
}
