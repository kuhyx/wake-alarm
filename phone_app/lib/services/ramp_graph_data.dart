import 'package:wake_alarm_sync/services/free_day_pool.dart';
import 'package:wake_alarm_sync/services/ramp_graph_service.dart';
import 'package:wake_alarm_sync/services/ramp_lost_days.dart';
import 'package:wake_alarm_sync/services/ramp_progress.dart';
import 'package:wake_alarm_sync/services/session_store.dart';
import 'package:wake_alarm_sync/services/sick_day_pool.dart';

/// Reads the local stores and builds the graph as of [now].
///
/// Re-read on every open, so a free or sick day marked since (on the phone,
/// or on the PC and pulled) shifts the forecast at once. An unreadable pool
/// reads as empty: the graph then over-counts missed days rather than
/// failing to draw.
Future<RampGraph> loadRampGraph({DateTime? now}) async {
  final earned = await RampProgress.load();
  final free = await readDayPool(
    'free-day',
    () async => (await FreeDayPool.open()).freeIsoDates(),
  );
  final sick = await readDayPool(
    'sick-day',
    () async => (await SickDayPool.open()).sickIsoDates(),
  );
  final sessions = await SessionStore().history();
  final dismiss = <String, int>{
    for (final s in sessions)
      s.date: s.startedAt.toLocal().hour * 60 + s.startedAt.toLocal().minute,
  };
  return buildRampGraph(
    now: now ?? DateTime.now(),
    earned: earned,
    free: free,
    sick: sick,
    lost: await loadLostDays(),
    dismiss: dismiss,
  );
}
