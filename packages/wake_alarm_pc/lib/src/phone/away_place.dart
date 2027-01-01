/// How far from home he woke up: not at home may still be in Warsaw.
///
/// An `away` event has the distance only when the phone measured it. A strange
/// Wi-Fi answers sooner, and then there is none. Such a morning takes the last
/// distance that was measured since the last morning at home: the same trip.
library;

import 'package:python_compat/python_compat.dart';
import 'package:wake_alarm_pc/src/phone/phone_events.dart';

/// Farther from home than this is not Warsaw: home is 4 km from the centre and
/// at most 22 km from the edge.
const int farFromHomeKm = 25;

// Written by home_presence.dart of the phone.
final RegExp _distance = RegExp(r'\b(\d+) (km|m) from home\b');

/// The distance in km on the away morning [day]; null when it is not known.
double? kmFromHome(List<PhoneEvent> events, String day) {
  final away = [
    for (final event in events)
      if (event.kind == 'away') (textOf(event.data['date']), event),
  ];
  final awayDays = {for (final (date, _) in away) date};
  if (!awayDays.contains(day)) return null;
  final lastHome = events
      .where((event) => event.kind == 'dismissed')
      .map((event) => event.instant)
      .nonNulls
      .map((at) => '${Day.of(at)}')
      .where((at) => !awayDays.contains(at) && at.compareTo(day) < 0)
      .fold('', (last, at) => at.compareTo(last) > 0 ? at : last);
  (String, String, double)? best;
  for (final (date, event) in away) {
    if (date.compareTo(lastHome) <= 0 || date.compareTo(day) > 0) continue;
    final km = _km(textOf(event.data['detail']));
    if (km == null) continue;
    final one = (date, event.at, km);
    if (best == null || _compare(one, best) > 0) best = one;
  }
  return best?.$3;
}

/// Whether the morning of [day] was outside Warsaw; not known is no.
bool isFar(List<PhoneEvent> events, String day) =>
    (kmFromHome(events, day) ?? 0) > farFromHomeKm;

double? _km(String detail) {
  final match = _distance.firstMatch(detail);
  if (match == null) return null;
  return double.parse(match[1]!) / (match[2] == 'km' ? 1 : 1000);
}

int _compare((String, String, double) a, (String, String, double) b) =>
    switch ((a.$1.compareTo(b.$1), a.$2.compareTo(b.$2))) {
      (0, 0) => a.$3.compareTo(b.$3),
      (0, final at) => at,
      (final date, _) => date,
    };
