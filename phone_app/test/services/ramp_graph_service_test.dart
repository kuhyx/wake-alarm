import 'package:flutter_test/flutter_test.dart';
import 'package:wake_alarm_sync/services/alarm_ramp.dart';
import 'package:wake_alarm_sync/services/ramp_graph_service.dart';

/// Every non-workday from [from] up to but excluding [to], as date keys.
Set<String> _nonWorkdays(DateTime from, DateTime to) => {
  for (var d = from; d.isBefore(to); d = DateTime(d.year, d.month, d.day + 1))
    if (!isWorkday(d)) rampDateKey(d),
};

void main() {
  final today = DateTime(2026, 11, 10); // a Tuesday
  final allEarned = _nonWorkdays(DateTime(2026, 9, 28), today);

  group('backfill', () {
    test('one point per calendar day from 2026-09-25 to today', () {
      final g = buildRampGraph(now: today, earned: allEarned);
      expect(g.history.first.day, DateTime(2026, 9, 25));
      expect(g.history.last.day, today);
      expect(
        g.history,
        hasLength(calendarDaysBetween(rampGraphStart, today) + 1),
      );
      expect(g.history.first.ringMinutes, 8 * 60);
      expect(g.history[1].ringMinutes, 7 * 60 + 59);
      for (final p in g.history) {
        expect(p.ringMinutes, rampMinutesOn(p.day, allEarned));
      }
    });

    test('marks: seed earned, workday hold, free, sick, missed', () {
      final earned = {...allEarned}
        ..remove('2026-10-02') // Fri: missed
        ..remove('2026-10-03') // Sat: free
        ..remove('2026-10-04'); // Sun: sick
      final g = buildRampGraph(
        now: today,
        earned: earned,
        free: {'2026-10-03'},
        sick: {'2026-10-04'},
      );
      RampDayMark on(int m, int d) =>
          g.history.firstWhere((p) => p.day == DateTime(2026, m, d)).mark;
      expect(on(9, 26), RampDayMark.earned); // a seed
      expect(on(9, 29), RampDayMark.hold); // Tue
      expect(on(10, 2), RampDayMark.missed);
      expect(on(10, 3), RampDayMark.free);
      expect(on(10, 4), RampDayMark.sick);
      expect(on(10, 5), RampDayMark.earned);
    });

    test('nothing before 2026-09-28 is ever missed; today is not past', () {
      final mon = DateTime(2026, 11, 9);
      expect(
        markFor(mon, mon, earned: {}, free: {}, sick: {}),
        RampDayMark.none,
      );
      expect(
        markFor(DateTime(2026, 9, 27), today, earned: {}, free: {}, sick: {}),
        RampDayMark.earned, // seed
      );
    });

    test('dismiss times keep only the last 30 mornings, no backfill', () {
      final dismiss = {
        for (var i = 1; i <= 40; i++)
          rampDateKey(DateTime(2026, 10, i)): 7 * 60 + i,
      };
      final g = buildRampGraph(now: today, earned: {}, dismiss: dismiss);
      expect(g.dismiss, hasLength(30));
      expect(g.dismiss.containsKey('2026-10-01'), isFalse);
    });
  });

  group('rate', () {
    test('under 14 days of data uses the ideal rate', () {
      final (rate, kind) = hitRateOn(
        DateTime(2026, 10, 5),
        earned: {},
        free: {},
        sick: {},
      );
      expect(kind, RampRateKind.ideal);
      expect(rate, 1);
    });

    test('observed rate is earned / eligible over the last 28 days', () {
      final window = _nonWorkdays(DateTime(2026, 10, 13), today);
      // Drop half the eligible days in the window.
      final kept = window.toList()..sort();
      final earned = {for (var i = 0; i < kept.length; i += 2) kept[i]};
      final (rate, kind) = hitRateOn(today, earned: earned, free: {}, sick: {});
      expect(kind, RampRateKind.observed);
      expect(rate, closeTo(earned.length / kept.length, 1e-9));
    });

    test('free and sick days are not eligible, so they do not lower it', () {
      const freeDay = '2026-11-06'; // a Friday in the window
      final earned = {...allEarned}..remove(freeDay);
      final (rate, _) = hitRateOn(
        today,
        earned: earned,
        free: {freeDay},
        sick: {},
      );
      expect(rate, 1);
    });
  });

  group('forecast', () {
    test('reaches 07:00 and never goes below it', () {
      final f = forecastRamp(today, earned: allEarned, free: {}, sick: {});
      expect(f.stalled, isFalse);
      expect(f.floorDate, isNotNull);
      expect(f.daysLeft, calendarDaysBetween(today, f.floorDate!));
      for (final p in f.points) {
        expect(p.ringMinutes, greaterThanOrEqualTo(rampFloorMinutes));
      }
      final at = f.points.firstWhere((p) => p.day == f.floorDate);
      expect(at.ringMinutes, rampFloorMinutes);
    });

    test('at the floor already: 06:00 reached, zero days left', () {
      final many = _nonWorkdays(DateTime(2026, 9, 28), DateTime(2027, 9));
      final f = forecastRamp(
        DateTime(2027, 9, 7),
        earned: many,
        free: {},
        sick: {},
      );
      expect(f.daysLeft, 0);
    });

    test('a stalled ramp (observed rate 0) has no projection', () {
      final f = forecastRamp(today, earned: {}, free: {}, sick: {});
      expect(f.rateKind, RampRateKind.observed);
      expect(f.stalled, isTrue);
      expect(f.points, isEmpty);
      expect(f.floorDate, isNull);
      expect(f.daysLeft, isNull);
    });

    test('future free and sick days are made up, so the floor date holds', () {
      final base = forecastRamp(today, earned: allEarned, free: {}, sick: {});
      final future = _nonWorkdays(
        DateTime(2026, 11, 11),
        DateTime(2026, 12, 11),
      );
      final free = future.take(4).toSet();
      final sick = future.skip(4).take(4).toSet();
      final made = forecastRamp(
        today,
        earned: allEarned,
        free: free,
        sick: sick,
      );
      expect(made.floorDate, base.floorDate);
      // Without the makeup days they would push it later.
      final lost = forecastRamp(
        today,
        earned: allEarned,
        free: free,
        sick: sick,
        lost: {},
      );
      expect(lost.floorDate!.isAfter(base.floorDate!), isTrue);
    });

    test('a lower hit rate projects a later 07:00', () {
      final kept = allEarned.toList()..sort();
      final half = {for (var i = 0; i < kept.length; i += 2) kept[i]};
      final fast = forecastRamp(today, earned: allEarned, free: {}, sick: {});
      final slow = forecastRamp(today, earned: half, free: {}, sick: {});
      expect(slow.hitRate, lessThan(fast.hitRate));
      expect(slow.floorDate!.isAfter(fast.floorDate!), isTrue);
    });
  });

  test('y range fits ring times and the floor; dismiss capped at +2 h', () {
    expect(yRangeFor([450, 460]), (358, 462));
    expect(yRangeFor([450, 460], dismiss: [470]), (358, 472));
    expect(yRangeFor([450, 460], dismiss: [900]), (358, 582));
  });

  test('formatMinutes pads', () {
    expect(formatMinutes(7 * 60 + 5), '07:05');
  });
}
