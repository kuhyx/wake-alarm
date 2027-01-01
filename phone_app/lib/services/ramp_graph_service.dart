import 'dart:math' as math;

import 'package:wake_alarm_sync/services/alarm_ramp.dart';

// The ramp graph's maths: the backfilled history and the forecast to 06:00.
//
// Pure Dart on purpose (no Flutter, no plugin, no clock): it runs the same on
// the phone and the desktop build, and every rule here is unit-tested.
//
// History is not logged anywhere: the ring time is a pure function of the
// earned set (`rampMinutesOn`), so it is recomputed for every calendar day
// from the first seed (2026-09-25, 07:59) to today and has no gaps. The
// dates lost to free and sick days come from the day pools. The
// forecast reuses the same function on a synthetic earned set, so the
// workday lag and the 06:00 floor match the real alarm exactly.

/// The first day the graph shows: the first seed date.
final DateTime rampGraphStart = DateTime(2026, 9, 25);

/// Calendar days the hit rate looks back over.
const int rampRateWindowDays = 28;

/// Fewer days of data than this uses the ideal rate.
const int rampRateMinDataDays = 14;

/// The forecast stops searching for the floor (06:00) after this many days.
const int rampForecastMaxDays = 3650;

/// What happened on one past (or today's) calendar day.
enum RampDayMark {
  /// A day whose dismissal earned a minute (or a seed): a non-workday, or a
  /// workday making up a lost one.
  earned,

  /// A free day: no ring, nothing earned.
  free,

  /// A sick day: no ring, nothing earned.
  sick,

  /// A non-workday on/after [rampMissedFrom] that earned nothing.
  missed,

  /// Tue-Thu: the ramp holds; no marker.
  hold,

  /// Today before it was earned, or a day with nothing to say.
  none,
}

/// Which hit rate the forecast assumes.
enum RampRateKind {
  /// Earned / eligible days over the last [rampRateWindowDays] days.
  observed,

  /// 1.0 on eligible days (4/7 per day): too little data yet.
  ideal,
}

/// One calendar day on the chart.
class RampPoint {
  /// Creates a point.
  const RampPoint(this.day, this.ringMinutes, this.mark);

  /// Local calendar date.
  final DateTime day;

  /// Scheduled ring time, minutes of day.
  final int ringMinutes;

  /// What the day was; [RampDayMark.none] on forecast days.
  final RampDayMark mark;
}

/// The forecast and the rate behind it.
class RampForecast {
  /// Creates a forecast.
  const RampForecast({
    required this.points,
    required this.rateKind,
    required this.hitRate,
    required this.floorDate,
    required this.daysLeft,
  });

  /// Future days, tomorrow onward; empty when [stalled].
  final List<RampPoint> points;

  /// Which rate is in use.
  final RampRateKind rateKind;

  /// Earned / eligible days assumed for the future.
  final double hitRate;

  /// First day whose ring time is the floor (06:00), or null without one.
  final DateTime? floorDate;

  /// Calendar days from today to [floorDate], or null.
  final int? daysLeft;

  /// No projection: the observed rate is zero.
  bool get stalled => hitRate <= 0;
}

/// History plus forecast, ready to plot.
class RampGraph {
  /// Creates a graph.
  const RampGraph({
    required this.history,
    required this.forecast,
    required this.dismiss,
  });

  /// One point per calendar day, [rampGraphStart] to today.
  final List<RampPoint> history;

  /// The projection from tomorrow on.
  final RampForecast forecast;

  /// Dismiss time (minutes of day) per date key, only days that exist.
  final Map<String, int> dismiss;

  /// Today's ring time.
  int get currentMinutes => history.last.ringMinutes;
}

DateTime _date(DateTime d) => DateTime(d.year, d.month, d.day);

DateTime _addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);

/// Calendar days from [from] to [to], DST-safe.
int calendarDaysBetween(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// What [day] was, judged against [today].
///
/// The missed rule (`DOCS-ramp.md`): a past non-workday on or after
/// [rampMissedFrom] that is not free, not sick and not earned. A day the
/// phone was off looks missed too.
RampDayMark markFor(
  DateTime day,
  DateTime today, {
  required Set<String> earned,
  required Set<String> free,
  required Set<String> sick,
}) {
  final key = rampDateKey(day);
  if (isWorkday(day)) {
    final madeUp = earned.contains(key) && !day.isBefore(rampMakeupFrom);
    return madeUp ? RampDayMark.earned : RampDayMark.hold;
  }
  if (earned.contains(key) || rampSeedDates.contains(key)) {
    return RampDayMark.earned;
  }
  if (sick.contains(key)) return RampDayMark.sick;
  if (free.contains(key)) return RampDayMark.free;
  final past = calendarDaysBetween(day, today) > 0;
  if (past && !day.isBefore(rampMissedFrom)) return RampDayMark.missed;
  return RampDayMark.none;
}

/// Whether [day] earns its own minute: a non-workday, not free, not sick.
bool isEligible(DateTime day, Set<String> free, Set<String> sick) {
  final key = rampDateKey(day);
  return !isWorkday(day) && !free.contains(key) && !sick.contains(key);
}

/// The hit rate and which kind it is, as of [today].
///
/// Days of data are calendar days since [rampGraphStart], capped at
/// [rampRateWindowDays]. Under [rampRateMinDataDays] the ideal rate (1.0)
/// is used; otherwise earned / eligible over the window before today.
(double, RampRateKind) hitRateOn(
  DateTime today, {
  required Set<String> earned,
  required Set<String> free,
  required Set<String> sick,
}) {
  final dataDays = math.min(
    rampRateWindowDays,
    math.max(0, calendarDaysBetween(rampGraphStart, today)),
  );
  if (dataDays < rampRateMinDataDays) return (1, RampRateKind.ideal);
  final all = {...earned, ...rampSeedDates};
  var eligible = 0;
  var hits = 0;
  for (var i = 1; i <= dataDays; i++) {
    final day = _addDays(today, -i);
    if (!isEligible(day, free, sick)) continue;
    eligible++;
    if (all.contains(rampDateKey(day))) hits++;
  }
  if (eligible == 0) return (0, RampRateKind.observed);
  return (hits / eligible, RampRateKind.observed);
}

/// Forecasts from the day after [today] until the floor (06:00) (or [minDays]).
///
/// Day by day: a future free or sick day earns 0; any other future
/// Mon/Fri/Sat/Sun, and any [isMakeupDay] for the [lost] dates, earns at the
/// hit rate ([hitRateOn]), accumulated as a fraction, and each time the sum
/// crosses a whole minute that day becomes a synthetic earned date. The ring
/// time per day is read with the real [rampMinutesOn]. [lost] defaults to
/// every free and sick day.
RampForecast forecastRamp(
  DateTime today, {
  required Set<String> earned,
  required Set<String> free,
  required Set<String> sick,
  Set<String>? lost,
  int minDays = 30,
}) {
  final gone = lost ?? {...free, ...sick};
  final (rate, kind) = hitRateOn(today, earned: earned, free: free, sick: sick);
  final todayMinutes = rampMinutesOn(today, earned, gone);
  if (todayMinutes <= rampFloorMinutes) {
    return RampForecast(
      points: [
        for (var i = 1; i <= minDays; i++)
          RampPoint(_addDays(today, i), rampFloorMinutes, RampDayMark.none),
      ],
      rateKind: kind,
      hitRate: rate,
      floorDate: today,
      daysLeft: 0,
    );
  }
  if (rate <= 0) {
    return RampForecast(
      points: const [],
      rateKind: kind,
      hitRate: rate,
      floorDate: null,
      daysLeft: null,
    );
  }
  final synthetic = {...earned};
  final points = <RampPoint>[];
  var accumulated = 0.0;
  var credited = 0;
  DateTime? floor;
  for (var i = 1; i <= rampForecastMaxDays; i++) {
    final day = _addDays(today, i);
    final minutes = rampMinutesOn(day, synthetic, gone);
    points.add(RampPoint(day, minutes, RampDayMark.none));
    if (minutes <= rampFloorMinutes && floor == null) floor = day;
    if (floor != null && i >= minDays) break;
    if (isEligible(day, free, sick) || isMakeupDay(day, synthetic, gone)) {
      accumulated += rate;
      if (accumulated.floor() > credited) {
        credited = accumulated.floor();
        synthetic.add(rampDateKey(day));
      }
    }
  }
  return RampForecast(
    points: points,
    rateKind: kind,
    hitRate: rate,
    floorDate: floor,
    daysLeft: floor == null ? null : calendarDaysBetween(today, floor),
  );
}

/// Builds the whole graph as of [now].
///
/// [dismiss] maps date keys to the dismiss time in minutes of day; only the
/// mornings that exist (the last 30) are kept, never backfilled. [lost] holds
/// the dates whose alarm stood down (`loadLostDays`); it defaults to every
/// [free] and [sick] day.
RampGraph buildRampGraph({
  required DateTime now,
  required Set<String> earned,
  Set<String> free = const {},
  Set<String> sick = const {},
  Set<String>? lost,
  Map<String, int> dismiss = const {},
}) {
  final gone = lost ?? {...free, ...sick};
  final today = _date(now);
  final start = today.isBefore(rampGraphStart) ? today : rampGraphStart;
  final history = <RampPoint>[
    for (var day = start; !day.isAfter(today); day = _addDays(day, 1))
      RampPoint(
        day,
        rampMinutesOn(day, earned, gone),
        markFor(day, today, earned: earned, free: free, sick: sick),
      ),
  ];
  final kept = dismiss.keys.toList()..sort();
  final recent = kept.length > 30 ? kept.sublist(kept.length - 30) : kept;
  return RampGraph(
    history: history,
    forecast: forecastRamp(
      today,
      earned: earned,
      free: free,
      sick: sick,
      lost: gone,
    ),
    dismiss: {for (final k in recent) k: dismiss[k]!},
  );
}

/// `HH:MM` of [minutes] past midnight.
String formatMinutes(int minutes) {
  final h = (minutes ~/ 60).toString().padLeft(2, '0');
  final m = (minutes % 60).toString().padLeft(2, '0');
  return '$h:$m';
}

/// The y-axis range `(low, high)` in minutes of day.
///
/// Fits [ring] and the 06:00 floor; with [dismiss] shown it widens to fit
/// those points, capped at two hours past the latest ring time.
(int, int) yRangeFor(Iterable<int> ring, {Iterable<int> dismiss = const []}) {
  var low = rampFloorMinutes;
  var high = rampFloorMinutes;
  for (final m in ring) {
    low = math.min(low, m);
    high = math.max(high, m);
  }
  final cap = high + 120;
  for (final m in dismiss) {
    high = math.max(high, math.min(m, cap));
    low = math.min(low, m);
  }
  return (low - 2, high + 2);
}
