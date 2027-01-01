import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wake_alarm_sync/services/alarm_policy.dart';
import 'package:wake_alarm_sync/services/alarm_ramp.dart';
import 'package:wake_alarm_sync/services/ramp_graph_service.dart';
import 'package:wake_alarm_sync/services/ramp_progress.dart';

/// A minute lost to a free or sick day moves to a Tuesday of a later week,
/// then to Wednesdays, then to Thursdays (kuhy, 2027-01-01).

DateTime _next(DateTime d) => DateTime(d.year, d.month, d.day + 1);

/// Every non-workday of [from, to) not in [lost], as date keys.
Set<String> _earned(DateTime from, DateTime to, [Set<String> lost = const {}]) {
  return {
    for (var d = from; d.isBefore(to); d = _next(d))
      if (!isWorkday(d) && !lost.contains(rampDateKey(d))) rampDateKey(d),
  };
}

/// Dismisses every alarm of [from, to) the app would ring, day by day, and
/// returns the makeup days it used. [earned] grows in place.
List<String> _live(
  DateTime from,
  DateTime to,
  Set<String> earned,
  Set<String> lost,
) {
  final used = <String>[];
  for (var d = from; d.isBefore(to); d = _next(d)) {
    final key = rampDateKey(d);
    if (lost.contains(key)) continue;
    if (isMakeupDay(d, earned, lost)) used.add(key);
    if (!isWorkday(d) || isMakeupDay(d, earned, lost)) earned.add(key);
  }
  return used;
}

void main() {
  final start = DateTime(2026, 9, 28);
  final friday = DateTime(2027); // 2027-01-01 is a Friday
  const fri = '2027-01-01';
  final tuesday = DateTime(2027, 1, 5);
  final wednesday = DateTime(2027, 1, 6);

  group('one lost Friday', () {
    final earned = _earned(start, tuesday, {fri});

    test('moves to the next Tuesday, and to no other workday', () {
      final all = {...earned};
      expect(_live(tuesday, DateTime(2027, 3), all, {fri}), ['2027-01-05']);
    });

    test('Tuesday rings a minute earlier and the week catches up', () {
      final monday = rampMinutesOn(DateTime(2027, 1, 4), earned, {fri});
      expect(rampMinutesOn(tuesday, earned, {fri}), monday - 1);
      final after = {...earned, '2027-01-05'};
      // Wednesday and Thursday hold Tuesday's time; Friday is back where it
      // would have been with no sick day at all.
      expect(rampMinutesOn(wednesday, after, {fri}), monday - 1);
      expect(rampMinutesOn(DateTime(2027, 1, 7), after, {fri}), monday - 1);
      final next = DateTime(2027, 1, 8);
      expect(
        rampMinutesOn(next, after, {fri}),
        rampMinutesOn(next, _earned(start, next)),
      );
    });

    test('a missed Tuesday never moves the alarm later, and stays owed', () {
      final tue = rampMinutesOn(tuesday, earned, {fri});
      expect(rampMinutesOn(wednesday, earned, {fri}), tue);
      expect(isMakeupDay(wednesday, earned, {fri}), isFalse);
      expect(isMakeupDay(DateTime(2027, 1, 12), earned, {fri}), isTrue);
    });

    test('a sick or free Tuesday passes it to the Tuesday after', () {
      final lost = {fri, '2027-01-05'};
      final all = {...earned};
      expect(_live(tuesday, DateTime(2027, 2), all, lost), ['2027-01-12']);
    });
  });

  test('nothing lost: no workday ever steps', () {
    final all = _earned(start, friday);
    expect(_live(friday, DateTime(2027, 3), all, const {}), isEmpty);
  });

  test('a missed alarm is not made up', () {
    final all = _earned(start, tuesday)..remove(fri);
    expect(_live(tuesday, DateTime(2027, 2), all, const {}), isEmpty);
  });

  test('a lost workday owes nothing: it had no minute', () {
    final all = _earned(start, tuesday);
    final used = _live(tuesday, DateTime(2027, 2), all, {'2027-01-06'});
    expect(used, isEmpty);
  });

  test('three lost days take three Tuesdays, not one week', () {
    final lost = {fri, '2027-01-02', '2027-01-03'};
    final all = _earned(start, tuesday, lost);
    expect(_live(tuesday, DateTime(2027, 3), all, lost), [
      '2027-01-05',
      '2027-01-12',
      '2027-01-19',
    ]);
  });

  test('days lost before the rule are made up; past workdays never are', () {
    const lost = {'2026-10-16', '2026-10-17'};
    final all = _earned(start, friday, lost);
    expect(isMakeupDay(DateTime(2026, 10, 20), all, lost), isFalse);
    expect(_live(friday, DateTime(2027, 3), all, lost), [
      '2027-01-05',
      '2027-01-12',
    ]);
  });

  group('out of Tuesdays', () {
    /// [weeks] whole weeks lost just before January.
    Set<String> weeksLost(int weeks) =>
        _earned(DateTime(2027, 1, 1 - 7 * weeks), friday);

    /// The day the ramp reaches the floor when every ring is dismissed.
    (DateTime, List<String>) run(Set<String> lost) {
      final all = _earned(start, friday, lost);
      final used = <String>[];
      var d = friday;
      while (rampMinutesOn(d, all, lost) > rampFloorMinutes) {
        used.addAll(_live(d, _next(d), all, lost));
        d = _next(d);
      }
      return (d, used);
    }

    int weekday(String key) => DateTime.parse(key).weekday;

    test('few lost days use Tuesdays only', () {
      final (_, used) = run(weeksLost(2));
      expect(used, hasLength(8));
      expect(used.map(weekday).toSet(), {DateTime.tuesday});
    });

    test('more use Wednesdays too, the earliest first', () {
      final (_, used) = run(weeksLost(5));
      expect(used, hasLength(20));
      expect(used.map(weekday).toSet(), {DateTime.tuesday, DateTime.wednesday});
      expect(used.take(2), ['2027-01-05', '2027-01-06']);
      expect(weekday(used.last), DateTime.tuesday);
    });

    test('still more use Thursdays', () {
      final (_, used) = run(weeksLost(11));
      expect(used.take(3), ['2027-01-05', '2027-01-06', '2027-01-07']);
    });

    test('06:00 arrives on the day it would have with nothing lost', () {
      final (planned, none) = run(const {});
      expect(none, isEmpty);
      for (final weeks in [1, 2, 5, 9]) {
        final (reached, _) = run(weeksLost(weeks));
        expect(reached, planned, reason: '$weeks weeks lost');
      }
    });
  });

  group('the app around it', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    test(
      'a dismissed makeup Tuesday is recorded, a plain one is not',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        await RampProgress.merge(_earned(start, tuesday, {fri}));
        expect(await RampProgress.recordDismiss(tuesday, lost: {}), isFalse);
        expect(await RampProgress.recordDismiss(tuesday, lost: {fri}), isTrue);
        expect(await RampProgress.load(), contains('2027-01-05'));
        expect(await RampProgress.recordDismiss(tuesday, lost: {fri}), isFalse);
        expect(
          await RampProgress.recordDismiss(wednesday, lost: {fri}),
          isFalse,
        );
      },
    );

    test('the alarm armed on Monday is already the earlier one', () {
      final earned = _earned(start, tuesday, {fri});
      final monday = DateTime(2027, 1, 4, 12);
      final held = AlarmPolicy.resolve(monday, null, earned);
      final moved = AlarmPolicy.resolve(monday, null, earned, null, null, {
        fri,
      });
      expect(moved.fireDate, '2027-01-05');
      expect(moved.hour * 60 + moved.minute, held.hour * 60 + held.minute - 1);
    });

    test('the graph steps on the Tuesday and marks it earned', () {
      final earned = {
        ..._earned(start, tuesday, {fri}),
        '2027-01-05',
      };
      final g = buildRampGraph(now: wednesday, earned: earned, sick: {fri});
      final tue = g.history.firstWhere((p) => p.day == tuesday);
      expect(tue.mark, RampDayMark.earned);
      expect(g.history.last.mark, RampDayMark.hold);
      expect(g.currentMinutes, tue.ringMinutes);
    });

    test('a sick day that keeps the alarm is not owed', () {
      final earned = _earned(start, friday, {'2026-12-12'});
      RampForecast forecast(Set<String>? lost) => forecastRamp(
        friday,
        earned: earned,
        free: {},
        sick: {'2026-12-12'},
        lost: lost,
      );
      int on(RampForecast f) =>
          f.points.firstWhere((p) => p.day == wednesday).ringMinutes;
      expect(on(forecast(null)), on(forecast({})) - 1);
    });

    test('a lost day no longer delays the forecast', () {
      final sick = {'2026-12-27'};
      final earned = _earned(start, friday);
      final lost = {...earned}..removeAll(sick);
      final f = forecastRamp(friday, earned: lost, free: {}, sick: sick);
      final ideal = forecastRamp(friday, earned: earned, free: {}, sick: {});
      expect(f.floorDate, ideal.floorDate);
    });
  });
}
