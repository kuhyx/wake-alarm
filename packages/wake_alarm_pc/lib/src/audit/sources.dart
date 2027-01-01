/// Where the audit reads what this PC did. It changes nothing.
library;

import 'dart:convert';
import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:wake_alarm_pc/src/audit/evidence.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';
import 'package:wake_alarm_pc/src/phone/phone_events.dart';
import 'package:wake_alarm_pc/src/phone/phone_log.dart';

/// From one instant until just before another.
typedef Span = ({DateTime from, DateTime to});

/// Whether [at] is in [span].
bool isIn(Span span, DateTime at) =>
    !at.isBefore(span.from) && at.isBefore(span.to);

/// The time that counts for [day] on this PC: from the day before, as the
/// clock is set then.
Span pcSpan(Day day) => (from: (day - 1).start, to: (day + 1).start);

/// The same for the phone, which may judge a morning five days later.
Span phoneSpan(Day day) => (from: (day - 1).start, to: (day + 6).start);

/// Runs a program; what it prints, or nothing when it fails.
typedef ReadProgram = Future<String> Function(List<String> line);

/// Reads the log of [home] around [day]: the named events, and when there was
/// anything at all.
(List<PcEvent>, List<DateTime>) readPcLog(WakeHome home, Day day) {
  final span = pcSpan(day);
  final (events, seen) = (<PcEvent>[], <DateTime>[]);
  final folder = home.state;
  if (!folder.existsSync()) return (events, seen);
  final files = [
    for (final file in folder.listSync().whereType<File>())
      if (file.uri.pathSegments.last.startsWith('events.jsonl')) file,
  ]..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    final text = utf8.decode(file.readAsBytesSync(), allowMalformed: true);
    for (final line in text.split('\n')) {
      final json = jsonOrNull(line);
      if (json is! Map<String, Object?>) continue;
      final at = localInstant(json['ts']);
      if (at == null || !isIn(span, at)) continue;
      seen.add(at);
      if (json['event'] case final String name) {
        events.add((
          at: at,
          name: name,
          fields: switch (json['fields']) {
            final Map<String, Object?> fields => fields,
            _ => const {},
          },
        ));
      }
    }
  }
  return (inOrder(events, (e) => e.at), seen..sort());
}

/// When this PC came up around [day], from the journal.
Future<List<Up>> readUps(Day day, [ReadProgram read = readProgram]) async {
  final span = pcSpan(day);
  final boots = jsonOrNull(
    await read(['journalctl', '--list-boots', '-o', 'json', '--no-pager']),
  );
  // Not `-k`: that has the kernel of this boot alone.
  final resumes = await read([
    'journalctl', '_TRANSPORT=kernel', //
    '--since', '${Day.of(span.from)} 00:00:00',
    '--until', '${Day.of(span.to)} 00:00:00',
    '-g', 'Waking up from system sleep state',
    '-o', 'json', '--no-pager',
  ]);
  final ups = <Up>[
    if (boots is List<Object?>)
      for (final boot in boots)
        if (boot case {'first_entry': final int first})
          (at: _at(first), kind: 'boot'),
    for (final line in resumes.split('\n'))
      if (jsonOrNull(line)
          case {'__REALTIME_TIMESTAMP': final String stamp} &&
              final Map<String, Object?> entry)
        if (int.tryParse(stamp) case final micros?)
          (
            at: _at(micros),
            kind: 'resume ${textOf(entry['MESSAGE']).split(' ').last}',
          ),
  ]..removeWhere((up) => !isIn(span, up.at));
  return inOrder(ups, (up) => up.at);
}

DateTime _at(int micros) => DateTime.fromMicrosecondsSinceEpoch(micros);

/// [items] by time; those of the same time stay as they are.
List<T> inOrder<T>(List<T> items, DateTime Function(T item) timeOf) {
  final order = [for (var at = 0; at < items.length; at++) at]
    ..sort(
      (a, b) => switch (timeOf(items[a]).compareTo(timeOf(items[b]))) {
        0 => a - b,
        final order => order,
      },
    );
  return [for (final at in order) items[at]];
}

/// Runs [line] and returns what it prints.
Future<String> readProgram(List<String> line) async {
  try {
    final result = await Process.run(
      line.first,
      line.sublist(1),
      stdoutEncoding: utf8,
    ).timeout(const Duration(minutes: 1));
    return result.exitCode == 0 ? result.stdout as String : '';
  } on Exception {
    return '';
  }
}
