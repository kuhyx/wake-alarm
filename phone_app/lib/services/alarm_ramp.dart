import 'dart:math' as math;

// The baseline wake time, lowered one *earned* minute at a time to 06:00.
//
// "Cooking the frog": a Monday/Friday/Saturday/Sunday morning whose alarm
// rang and was dismissed that same day earns one minute, and the alarm moves
// a minute earlier from the next non-workday on. Workdays (Tue/Wed/Thu) earn
// nothing and hold the latest earned time; a missed alarm earns nothing.
// 06:00 is the floor, for good (kuhy, 2026-12-13: past 07:00 the same ramp
// walks on down to 06:00).
//
// A free or sick day never rings, so its minute moves to a Tuesday of a later
// week (kuhy, 2027-01-01): that Tuesday is a *makeup day* and steps and earns
// like a Friday. When the Tuesdays run out, Wednesdays, then Thursdays.
//
// The earned dates are a grow-only set (`RampProgress`, synced so a reinstall
// gets them back): each date counts once, so no bug can run it away, and the
// time is a pure function of the set and the day the alarm fires on.

/// Mirror of `freedays.WORKDAYS` (Tue/Wed/Thu), which Dart cannot import;
/// `wake_alarm/tests/test_workday_mirrors.py` fails when it drifts.
const Set<int> workdays = {
  DateTime.tuesday,
  DateTime.wednesday,
  DateTime.thursday,
};

/// Minutes of day before anything was earned (08:00).
const int rampStartMinutes = 8 * 60;

/// The floor the ramp stops at, for good (06:00). It was 07:00 until
/// 2026-12-13; the minutes keep counting, so nothing jumps.
const int rampFloorMinutes = 6 * 60;

/// The first ring at or before 07:00 moves the PC shutdown ceiling to 22:00
/// and the phone curfew with it (`AlarmScheduler` tells focus-owner).
const int rampSevenMinutes = 7 * 60;

/// Minutes earned before earned dates were recorded: the three dismissed
/// mornings that had already taken the alarm to 07:59 (Sat), 07:58 (Sun) and
/// 07:57 (Mon) when the ramp stopped being a pure calendar count, 2026-09-27.
const Set<String> rampSeedDates = {'2026-09-25', '2026-09-26', '2026-09-27'};

/// The first day after the seeds: a non-workday from here on is earned, missed
/// or lost to a free or sick day.
final DateTime rampMissedFrom = DateTime(2026, 9, 28);

/// The first day a workday can make up a lost minute. Losses from before it
/// (back to [rampMissedFrom]) are made up too; no earlier workday is, so the
/// past ring times stay what they were.
final DateTime rampMakeupFrom = DateTime(2027);

/// `HH:MM` of the ramp floor (06:00), for captions.
String get rampFloorLabel =>
    '${(rampFloorMinutes ~/ 60).toString().padLeft(2, '0')}:'
    '${(rampFloorMinutes % 60).toString().padLeft(2, '0')}';

/// Whether [day] is a weekly workday, on which the ramp holds.
bool isWorkday(DateTime day) => workdays.contains(day.weekday);

/// `YYYY-MM-DD` of [day]'s local calendar date.
String rampDateKey(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';

/// Baseline wake time for an alarm firing on [day], in minutes of day.
///
/// Counts the earned dates strictly before the most recent step day (a
/// non-workday or an [isMakeupDay]) on or before [day], so a minute earned on
/// Monday first shows on Friday and Tuesday-Thursday ring at Monday's time --
/// unless the week has a makeup day, which already shows it. [lost] holds the
/// free and sick dates. Date keys compare as strings, so DST cannot skew the
/// count.
int rampMinutesOn(
  DateTime day,
  Set<String> earned, [
  Set<String> lost = const <String>{},
]) {
  var step = DateTime(day.year, day.month, day.day);
  while (isWorkday(step) && !isMakeupDay(step, earned, lost)) {
    step = DateTime(step.year, step.month, step.day - 1);
  }
  final minutes = rampStartMinutes - _earnedBefore(rampDateKey(step), earned);
  return math.max(rampFloorMinutes, minutes);
}

/// Whether the workday [day] makes up a minute lost to a free or sick day.
///
/// Minutes owed are the [lost] non-workdays before [day] that earned nothing,
/// less the makeup days already earned; one stays owed until it is earned, so
/// a makeup day that is itself sick, free or missed passes it on. Each goes to
/// a Tuesday of its own. Wednesdays join only when more is owed than there are
/// Tuesdays left before the ramp would have reached the floor with nothing
/// lost, and Thursdays when the Wednesdays run out too.
bool isMakeupDay(DateTime day, Set<String> earned, Set<String> lost) {
  final date = DateTime(day.year, day.month, day.day);
  final key = rampDateKey(date);
  if (!isWorkday(date) || date.isBefore(rampMakeupFrom)) return false;
  if (earned.contains(key)) return true;
  if (lost.contains(key)) return false;
  final owed = _owedBefore(key, earned, lost);
  if (owed <= 0) return false;
  // Every non-workday left would have earned one of these, lost or not.
  var regular =
      rampStartMinutes - rampFloorMinutes - _earnedBefore(key, earned) - owed;
  var room = 0;
  for (
    var next = DateTime(date.year, date.month, date.day + 1);
    regular > 0;
    next = DateTime(next.year, next.month, next.day + 1)
  ) {
    if (!isWorkday(next)) {
      regular--;
    } else if (next.weekday < date.weekday &&
        !lost.contains(rampDateKey(next))) {
      room++;
    }
  }
  return owed > room;
}

/// Minutes lost to free and sick days before [cutoff] and not yet made up.
int _owedBefore(String cutoff, Set<String> earned, Set<String> lost) {
  final from = rampDateKey(rampMissedFrom);
  final gone = lost.where((key) {
    final date = DateTime.tryParse(key);
    return date != null &&
        key.compareTo(from) >= 0 &&
        key.compareTo(cutoff) < 0 &&
        !isWorkday(date) &&
        !earned.contains(key);
  });
  final madeUp = earned.where((key) {
    final date = DateTime.tryParse(key);
    return date != null &&
        key.compareTo(cutoff) < 0 &&
        isWorkday(date) &&
        !date.isBefore(rampMakeupFrom);
  });
  return gone.length - madeUp.length;
}

/// Minutes earned before [cutoff], the seeds included.
int _earnedBefore(String cutoff, Set<String> earned) =>
    {...earned, ...rampSeedDates}.where((key) {
      final date = DateTime.tryParse(key);
      return date != null &&
          key.compareTo(cutoff) < 0 &&
          (!isWorkday(date) || !date.isBefore(rampMakeupFrom));
    }).length;
