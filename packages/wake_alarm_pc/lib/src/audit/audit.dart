/// The report about one morning, which Claude reads: what was expected, what
/// happened on the phone and on this PC, and first of all what did not match.
///
/// The reports are outside the repo, as they are personal.
library;

import 'dart:io';

import 'package:freedays/freedays.dart';
import 'package:python_compat/python_compat.dart';
import 'package:wake_alarm_pc/src/audit/checks.dart';
import 'package:wake_alarm_pc/src/audit/evidence.dart';
import 'package:wake_alarm_pc/src/audit/sources.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';
import 'package:wake_alarm_pc/src/day/days_off.dart';
import 'package:wake_alarm_pc/src/day/workday_penalty.dart';
import 'package:wake_alarm_pc/src/phone/phone_events.dart';
import 'package:wake_alarm_pc/src/phone/phone_log.dart';
import 'package:wake_alarm_pc/src/phone/phone_view.dart';
import 'package:wake_alarm_pc/src/rtc/rtc_plan.dart';
import 'package:wake_alarm_pc/src/sync/alarm_source.dart';
import 'package:wake_alarm_pc/src/trigger.dart';

/// Gathers the facts and writes the report.
class Audit {
  /// Creates it; tests pass a [read] that answers for the journal.
  const new(this.home, this.alarms, this.daysOff, {this.read = readProgram});

  /// The files and the clock.
  final WakeHome home;

  /// Where the time of the alarm comes from, and the phone.
  final AlarmSource alarms;

  /// The free and the sick days.
  final DaysOff daysOff;

  /// Reads the journal.
  final ReadProgram read;

  /// The file of the report about [day].
  File fileOf(Day day) => File('${home.incidents.path}/$day.md');

  /// The report about [day], and how many things did not match.
  Future<(String, int)> report(Day day) async {
    final published = await alarms.phone.fetch();
    final facts = await _gather(day, published ?? const []);
    final checks = runChecks(facts);
    final flags = flagsOf(checks);
    final top = [
      ...flags,
      if (published == null)
        'MISMATCH firebase: unreachable -- phone side not audited',
    ];
    return (_render(facts, checks, top), flags.length);
  }

  /// Writes [text] for [day]; false, with a warning, if that fails.
  bool write(Day day, String text, int flags) {
    final file = fileOf(day);
    try {
      file
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(text);
    } on FileSystemException catch (error) {
      home.warn('The report was NOT written: $error');
      return false;
    }
    home.log.event('audit_written', file.path, {
      'day': '$day',
      'path': file.path,
      'flags': flags,
    });
    return true;
  }

  Future<Evidence> _gather(Day day, List<Published> published) async {
    final view = PhoneView.of(phoneLogsOf(published, home.log));
    final (events, seen) = readPcLog(home, day);
    final used = events
        .where((e) => e.name == 'fallback_tick')
        .map((e) => localInstant(e.fields['alarm']))
        .nonNulls
        .where((at) => Day.of(at) == day)
        .firstOrNull;
    final span = phoneSpan(day);
    return Evidence(
      day: day,
      now: home.now(),
      alarmAt: used ?? alarmOn(await alarms.today(), day),
      alarmFrom: used == null ? 'current alarm, assumed' : 'PC fallback tick',
      isWorkday: isWorkday(day),
      freeDay: await daysOff.isFree(day),
      sickDay: await daysOff.isSick(day),
      pc: events,
      seen: seen,
      ups: await readUps(day, read),
      penaltyOf: WorkdayPenalty(home, daysOff).issued,
      phone: inOrder([
        for (final event in view.events)
          if (event.instant case final at? when isIn(span, at)) event,
      ], (event) => event.instant!),
      phoneRang: view.ringDay == '$day',
      stick: view.stick,
      lastPush: switch (view.lastPush) {
        final at? => DateTime.fromMicrosecondsSinceEpoch(
          (at * Duration.microsecondsPerSecond).round(),
        ),
        null => null,
      },
    );
  }

  String _render(Evidence facts, List<Check> checks, List<String> flags) {
    final day = facts.day;
    final kind = facts.sickDay
        ? 'sick day'
        : facts.freeDay
        ? 'free day'
        : facts.isWorkday
        ? 'stick day'
        : 'carrot day';
    final rows = _timeline(facts);
    return [
      '# Wake audit $day (${weekdayOf(day)}, $kind)',
      '',
      '## Flags',
      '',
      for (final flag in flags.isEmpty ? const ['none'] : flags) '- $flag',
      '',
      '## Checks',
      '',
      for (final (:name, :ok, :detail) in checks)
        '- [${ok == null
            ? '-'
            : ok
            ? 'x'
            : ' '}] $name: $detail',
      '',
      '## Phone state now',
      '',
      '- stick_state: ${_stickText(facts.stick)}',
      '- workday_penalty.json issued: ${facts.penaltyOf ?? 'none'}',
      '',
      '## Timeline',
      '',
      '| time | source | event | details |',
      '|---|---|---|---|',
      if (rows.isEmpty) '| | | (nothing recorded) | |' else ...rows,
      '',
    ].join('\n');
  }

  static String _stickText(StickState? stick) {
    if (stick == null) return 'not published';
    return 'streak ${stick.streak}, '
        'locked through ${stick.lockedThrough ?? 'never'}, '
        'last miss ${stick.lastMiss ?? 'never'}';
  }

  List<String> _timeline(Evidence facts) {
    final day = facts.day;
    final shown = (
      from: day.start.subtract(const Duration(hours: 6)),
      to: (day + 1).start,
    );
    final rows = [
      for (final (:at, :name, :fields) in facts.pc)
        if (isIn(shown, at)) (at, _row(at, 'PC', name, fields)),
      for (final event in facts.phone)
        if (event.instant case final at?
            when isIn(shown, at) || event.data['date'] == '$day')
          (at, _row(at, 'phone', event.kind, event.data)),
      for (final (:at, :kind) in facts.ups)
        if (isIn(shown, at)) (at, _row(at, 'kernel', kind, const {})),
    ];
    return [for (final (_, row) in inOrder(rows, (row) => row.$1)) row];
  }

  static String _row(
    DateTime at,
    String source,
    String name,
    Map<String, Object?> data,
  ) {
    final keys = data.keys.toList()..sort(compareByCodePoint);
    final details = [for (final key in keys) '$key=${pythonStrOf(data[key])}'];
    final date = '${Day.of(at)}'.substring(5);
    return '| $date ${secondsText(at)} | $source | $name '
        '| ${details.join(', ')} |';
  }
}
