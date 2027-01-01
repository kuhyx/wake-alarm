/// Once, and without a sound: do the monitors take a ring with nobody logged
/// in? At night the speakers are off at the knob, so it must come from there.
library;

import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:wake_alarm_pc/src/base/event_memory.dart';
import 'package:wake_alarm_pc/src/base/local_iso.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';
import 'package:wake_alarm_pc/src/ring/commands.dart';
import 'package:wake_alarm_pc/src/ring/ring_backend.dart';

/// Starts the check in the 5 minutes before the alarm of [alarmAt], if it was
/// never done; what came of it, or null when it is not due.
Future<String?> maybeProbe(
  WakeHome home,
  Commands commands, {
  required String uid,
  required DateTime now,
  required DateTime alarmAt,
}) async {
  final done = File('${home.state.path}/ring_probe_done');
  final from = alarmAt.subtract(const Duration(minutes: 5));
  if (done.existsSync() || now.isBefore(from) || !now.isBefore(alarmAt)) {
    return null;
  }
  final (graphical, why) = await graphicalSession(commands, uid);
  if (graphical) {
    const waiting = 'waiting_for_no_session';
    EventMemory(home).logChange(
      'ring_probe',
      '${Day.of(now)}|$waiting',
      waiting,
      {'session': why},
    );
    return waiting;
  }
  final (ok, said) = await commands.run([
    'sudo', '-n', 'systemctl', 'start', 'wake-alarm-ring-probe.service', //
  ]);
  final result = ok ? 'started' : 'failed';
  home.log.event('ring_probe', result, {'session': why, 'output': said});
  if (ok) {
    done
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(localIso(now));
  }
  return result;
}
