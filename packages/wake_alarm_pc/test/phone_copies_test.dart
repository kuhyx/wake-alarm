/// The phone has its own copies of numbers that the PC acts on: its cards
/// promise them, and its native code decides with some. It cannot import them,
/// so this reads its source: a number changed on one side fails here, and not
/// on a morning.
library;

import 'dart:io';

import 'package:freedays/freedays.dart';
import 'package:test/test.dart';
import 'package:wake_alarm_pc/src/day/session_rules.dart';
import 'package:wake_alarm_pc/src/fallback/morning_rules.dart';
import 'package:wake_alarm_pc/src/fallback/ring_latch.dart';

import 'python_twin.dart';

const _kotlinFolder = 'android/app/src/main/kotlin/com/kuhy/wake_alarm_sync';

/// The first group of [pattern] in [file] of the phone app.
String _read(String file, String pattern) {
  final text = File('${repoRoot.path}/phone_app/$file').readAsStringSync();
  final found = RegExp(pattern, dotAll: true).firstMatch(text);
  if (found == null) fail('$file has no $pattern');
  return found[1]!;
}

String _dart(String pattern) => _read('lib/services/stakes.dart', pattern);

String _kotlin(String pattern) => _read('$_kotlinFolder/Stakes.kt', pattern);

const _names = [
  'monday', 'tuesday', 'wednesday', 'thursday', //
  'friday', 'saturday', 'sunday',
];

/// The numbers of the days that [text] names, as in [DateTime.weekday].
Set<int> _days(String text) => {
  for (final (index, name) in _names.indexed)
    if (text.toLowerCase().contains(name)) index + 1,
};

void main() {
  test('the durations of the cards', () {
    for (final MapEntry(key: name, value: pc) in {
      'stickGrace': graceOfNone,
      'provisionalGrace': liveGrace,
      'pcPhoneSilentAfter': phoneSilent,
      'pcRingCap': ringCap,
    }.entries) {
      final minutes = _dart('const $name = Duration\\(minutes: (\\d+)\\);');
      expect(Duration(minutes: int.parse(minutes)), pc, reason: name);
    }
  });

  test('the times of the cards', () {
    for (final MapEntry(key: name, value: (hour, minute)) in {
      'provisionalCap': liveEnd,
      'completedUntil': earnedEnd,
    }.entries) {
      expect(
        _dart('const ClockTime $name = \\((.*?)\\);'),
        'hour: $hour, minute: $minute',
        reason: name,
      );
    }
  });

  test('the grace and the lockdown of the native code', () {
    final grace = _kotlin(r'const val STICK_GRACE_MINUTES = (\d+)');
    expect(Duration(minutes: int.parse(grace)), graceOfNone);
    expect(
      _kotlin(r'const val STICK_LOCKDOWN_MAX_DAYS = (\d+)'),
      _dart(r'const stickLockdownMaxDays = (\d+);'),
    );
  });

  test('the workdays of both', () {
    final workdays = {
      for (var day = 1; day <= 7; day++)
        // 2027-02-01 is a Monday.
        if (isWorkday(Day(2027, 2, day))) day,
    };
    expect(workdays, {2, 3, 4});
    expect(
      _days(
        _read(
          'lib/services/alarm_ramp.dart',
          r'const Set<int> workdays = \{(.*?)\};',
        ),
      ),
      workdays,
    );
    expect(
      _days(
        _read(
          '$_kotlinFolder/WorkdayStick.kt',
          r'STICK_DAYS =\s*setOf\((.*?)\)',
        ),
      ),
      workdays,
    );
  });
}
