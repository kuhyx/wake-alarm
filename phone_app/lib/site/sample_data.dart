/// Invented mornings, so a first visit shows the app in use.
library;

import 'package:shared_preferences/shared_preferences.dart';
import 'package:wake_alarm_sync/services/alarm_ramp.dart';
import 'package:wake_alarm_sync/services/morning_session.dart';
import 'package:wake_alarm_sync/services/ramp_progress.dart';
import 'package:wake_alarm_sync/services/room_proof_settings.dart';
import 'package:wake_alarm_sync/services/session_store.dart';
import 'package:wake_alarm_sync/services/session_tag_settings.dart';

/// Stand-in tags: what each button on the page taps, in the order the app
/// registers them (two for the ring, three for the morning session).
const Map<String, String> siteTags = <String, String>{
  'Door': 'site-door',
  'Kitchen': 'site-kitchen',
  'Bathroom': 'site-bathroom',
  'Wardrobe': 'site-wardrobe',
  'Desk': 'site-desk',
};

const String _kSeeded = 'site.seeded';

/// Writes the samples once, dated back from [now].
Future<void> seedSampleData(SharedPreferences prefs, DateTime now) async {
  if (prefs.getBool(_kSeeded) ?? false) return;
  final ids = siteTags.values.toList();
  await RoomProofSettings.replaceAll(ids.sublist(0, 2), '');
  await SessionTagSettings.replaceAll(ids.sublist(2), '');

  DateTime daysAgo(int n, [int hour = 7, int minute = 0]) =>
      DateTime(now.year, now.month, now.day - n, hour, minute);

  await RampProgress.merge(<String>[
    for (var n = 1; n <= 60; n++)
      if (!isWorkday(daysAgo(n)) && n % 5 != 0) rampDateKey(daysAgo(n)),
  ]);

  final store = SessionStore(prefs: prefs);
  // Oldest first: archive puts each new one on top.
  for (var n = 7; n >= 1; n--) {
    final start = daysAgo(n, 7, n);
    final failed = n == 4;
    await store.archive(
      MorningSession(
        date: rampDateKey(start),
        startedAt: start,
        updatedAt: start.add(const Duration(minutes: 30)),
        passedAt: <SessionLeg, DateTime>{
          for (final leg in SessionLeg.values)
            if (!failed || leg.index < 2)
              leg: start.add(Duration(minutes: 5 * (leg.index + 1))),
        },
        passedHow: <SessionLeg, LegPass>{
          for (final leg in SessionLeg.values)
            if (!failed || leg.index < 2) leg: LegPass.tag,
        },
        weightKg: 72.4 + (n % 3) * 0.3,
        energy: 2 + n % 3,
        reRings: failed ? MorningSession.maxReRings : 0,
        outcome: failed ? SessionOutcome.failed : SessionOutcome.completed,
      ),
    );
  }
  await prefs.setBool(_kSeeded, true);
}
