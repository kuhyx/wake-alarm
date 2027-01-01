/// Stand-ins for what touches this PC or the network, so that a test can
/// never make a sound, set the clock or read the real login.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';
import 'package:wake_alarm_pc/src/base/wake_log.dart';
import 'package:wake_alarm_pc/src/cli/parts.dart';
import 'package:wake_alarm_pc/src/cli/wake_runner.dart';
import 'package:wake_alarm_pc/src/day/days_off.dart';
import 'package:wake_alarm_pc/src/phone/phone_log.dart';
import 'package:wake_alarm_pc/src/ring/commands.dart';
import 'package:wake_alarm_pc/src/sync/phone_store.dart';

import 'twin_home.dart';

/// Writes down each program instead of starting it.
class FakeCommands extends Commands {
  /// All the lines, in order; a stop of a player is `stop NAME`.
  final List<String> lines = [];

  /// The lines with one of these words fail.
  final Set<String> broken = {};

  /// Whether someone sits at the PC.
  bool session = true;

  /// The exit code of each player at once; null is a player that plays on.
  int? ends;

  @override
  Future<(bool, String)> run(List<String> line) async {
    final text = line.join(' ');
    lines.add(text);
    if (broken.any(text.contains)) return (false, 'broken');
    if (text.contains('show-seat')) {
      return (true, 'ActiveSession=${session ? '2' : ''}');
    }
    if (text.contains('show-session')) {
      return (true, 'Type=x11\nActive=yes\nUser=1000');
    }
    return (true, '');
  }

  @override
  Future<Player> start(List<String> line, {bool group = false}) async {
    final text = line.join(' ');
    lines.add(text);
    if (broken.any(text.contains)) {
      throw ProcessException(line.first, const [], 'broken');
    }
    return _FakePlayer(this, line.first.split('/').last);
  }
}

class _FakePlayer implements Player {
  new(this._commands, this._name);

  final FakeCommands _commands;
  final String _name;

  @override
  int? get exitCode => _name == 'pw-play' ? _commands.ends : null;

  @override
  Future<void> stop() async => _commands.lines.add('stop $_name');
}

/// A phone without a network. Null [logs]: Firebase does not answer.
class FakePhone extends PhoneStore {
  /// Creates it.
  new(super.home, this.logs);

  /// What the phone published.
  List<Published>? logs;

  /// How often it was asked.
  int asked = 0;

  @override
  Future<List<Published>?> fetch({
    bool offline = false,
    bool throwRefused = false,
  }) async {
    asked++;
    return logs;
  }
}

/// Free and sick days from two sets.
class FakeDays extends DaysOff {
  /// Creates it.
  new(super.home) : super(pull: () async => false);

  /// The free days.
  final Set<String> freeDays = {};

  /// The sick days.
  final Set<String> sickDays = {};

  /// How often the pool was brought up to date.
  int pulls = 0;

  @override
  Future<bool> isFree(Day day) async => freeDays.contains('$day');

  @override
  Future<bool> isSick(Day day, {bool pull = false}) async {
    if (pull) pulls++;
    return sickDays.contains('$day');
  }
}

/// A phone that published [fields], with the alarm at [alarm].
List<Published> phoneWith(
  DateTime now, {
  (int, int) alarm = (7, 0),
  Map<String, Object?> fields = const {},
}) {
  final stamp = '${now.toUtc().toIso8601String().substring(0, 23)}Z-0000-dev';
  final all = {'alarm_hour': alarm.$1, 'alarm_minute': alarm.$2, ...fields};
  return [
    (
      'dev',
      jsonEncode({
        'alarm': {
          'id': 'alarm',
          'deleted': false,
          'deleted_hlc': null,
          'fields': {
            for (final MapEntry(:key, :value) in all.entries)
              key: [value, stamp],
          },
        },
      }),
    ),
  ];
}

/// One event of the phone.
Map<String, Object?> phoneEvent(
  String at,
  String kind, [
  Map<String, Object?> data = const {},
]) => {'at': at, 'kind': kind, 'data': data};

/// A whole PC in a folder of its own.
class FakePc {
  /// The PC at [now].
  new(this.now) : folder = Directory.systemTemp.createTempSync('wake_pc') {
    final key = File('${folder.path}/key')..writeAsStringSync(testKey);
    final code = Directory('${folder.path}/code')..createSync();
    home = WakeHome(
      folder.path,
      code: code.path,
      clock: () => now,
      keyFile: key,
      log: WakeLog(
        'test',
        folder: Directory('${folder.path}/.local/state/wake_alarm'),
        clock: () => now,
        journal: journal.add,
      ),
    );
    phone = FakePhone(home, phoneWith(now));
    days = FakeDays(home);
  }

  /// Its home folder.
  final Directory folder;

  /// The clock, which a test may move.
  DateTime now;

  /// The lines of the journal.
  final List<String> journal = [];

  /// The programs.
  final FakeCommands commands = FakeCommands();

  /// Its files.
  late final WakeHome home;

  /// The phone.
  late final FakePhone phone;

  /// The days off.
  late final FakeDays days;

  /// Ends a ring, as systemd does.
  final Completer<void> ended = Completer();

  /// What [journalctl] says, by a word of its line.
  final Map<String, String> reads = {};

  /// The alarm that the clock of the hardware holds.
  File get clockFile => File('${folder.path}/wakealarm');

  /// Since when the PC goes down at 22:00.
  File get sevenFrom => File('${folder.path}/seven_from');

  /// The parts of the program.
  WakeParts parts([String? _]) => WakeParts(
    home,
    uid: '1000',
    runtime: '${folder.path}/run',
    ended: () => ended.future,
    phone: phone,
    daysOff: days,
    commands: commands,
    sevenFrom: sevenFrom,
    rtcFile: clockFile,
    read: (line) async => reads.entries
        .where((e) => line.join(' ').contains(e.key))
        .map((e) => e.value)
        .join(),
  );

  /// Runs the program: its exit code and what it printed.
  Future<(int, String)> run(List<String> words) async {
    final said = <String>[];
    final code = await runWake(words, parts, say: said.add, complain: said.add);
    return (code, said.join('\n'));
  }

  /// The events so far, as `name: reason`.
  List<String> get events => [for (final (name, _) in _logged) name];

  /// The fields of the last event [name].
  Map<String, Object?> fieldsOf(String name) =>
      _logged.lastWhere((e) => e.$1 == name).$2;

  Iterable<(String, Map<String, Object?>)> get _logged sync* {
    final file = File('${home.state.path}/events.jsonl');
    if (!file.existsSync()) return;
    for (final line in file.readAsLinesSync()) {
      if (jsonDecode(line) case {
        'event': final String name,
        'fields': final Object? fields,
      }) {
        yield (name, (fields ?? const {}) as Map<String, Object?>);
      }
    }
  }

  /// Takes the folder away.
  void remove() => folder.deleteSync(recursive: true);
}
