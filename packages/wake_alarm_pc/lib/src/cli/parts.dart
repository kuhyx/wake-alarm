/// Puts the parts together for one run of the program.
library;

import 'dart:io';

import 'package:wake_alarm_pc/src/audit/audit.dart';
import 'package:wake_alarm_pc/src/audit/sources.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';
import 'package:wake_alarm_pc/src/base/wake_log.dart';
import 'package:wake_alarm_pc/src/day/days_off.dart';
import 'package:wake_alarm_pc/src/day/session_refresh.dart';
import 'package:wake_alarm_pc/src/day/workday_penalty.dart';
import 'package:wake_alarm_pc/src/fallback/evening_ring.dart';
import 'package:wake_alarm_pc/src/fallback/morning_ring.dart';
import 'package:wake_alarm_pc/src/fallback/ring_desk.dart';
import 'package:wake_alarm_pc/src/ring/commands.dart';
import 'package:wake_alarm_pc/src/ring/ring_loop.dart';
import 'package:wake_alarm_pc/src/ring/ring_wav.dart';
import 'package:wake_alarm_pc/src/rtc/rtc_alarm.dart';
import 'package:wake_alarm_pc/src/rtc/rtc_plan.dart';
import 'package:wake_alarm_pc/src/strip/session_strip.dart';
import 'package:wake_alarm_pc/src/strip/status_bar.dart';
import 'package:wake_alarm_pc/src/sync/alarm_source.dart';
import 'package:wake_alarm_pc/src/sync/phone_store.dart';
import 'package:wake_alarm_pc/src/trigger.dart';

/// Every part, over one home folder.
class WakeParts {
  /// Creates it; tests pass what touches this PC.
  new(
    this.home, {
    required this.uid,
    required this.runtime,
    required this.ended,
    PhoneStore? phone,
    DaysOff? daysOff,
    this.commands = const Commands(),
    this.sevenFrom,
    this.rtcFile,
    this.read = readProgram,
  }) : phone = phone ?? PhoneStore(home),
       daysOff = daysOff ?? DaysOff(home);

  /// Those of this PC. Without a [component] the log is the journal alone.
  factory real(String user, {String? component}) {
    final state = Directory('$user/.local/state/wake_alarm');
    final uid = _ownUid();
    return WakeParts(
      WakeHome(
        user,
        code: '$user/src/wake-alarm/wake_alarm',
        log: component == null ? null : WakeLog(component, folder: state),
      ),
      uid: uid,
      runtime: Platform.environment['XDG_RUNTIME_DIR'] ?? '/run/user/$uid',
      ended: () => ProcessSignal.sigterm.watch().first,
    );
  }

  /// The files, the clock and the log.
  final WakeHome home;

  /// The user.
  final String uid;

  /// The folder of the session of this user.
  final String runtime;

  /// Completes when systemd wants the program to stop.
  final Future<void> Function() ended;

  /// Where the phone publishes.
  final PhoneStore phone;

  /// The free and the sick days.
  final DaysOff daysOff;

  /// What starts programs.
  final Commands commands;

  /// Since when the PC goes down at 22:00; null for the real file.
  final File? sevenFrom;

  /// The alarm of the hardware clock; null for the real one.
  final File? rtcFile;

  /// What reads the journal.
  final ReadProgram read;

  /// The time of the alarm.
  AlarmSource get alarms => AlarmSource(phone);

  /// What starts the morning routine.
  Trigger get trigger => Trigger(
    home,
    alarms: alarms,
    daysOff: daysOff,
    commands: commands,
    sevenFrom: sevenFrom,
  );

  /// The file of the morning.
  SessionRefresh get session => SessionRefresh(
    home,
    phone: phone,
    penalty: WorkdayPenalty(home, daysOff),
  );

  /// The reminder.
  SessionStrip get strip => SessionStrip(
    home,
    StatusBar(home: home.home, runtime: runtime, uid: int.tryParse(uid)),
  );

  /// The clock of the hardware.
  RtcPlan get rtc => RtcPlan(
    home,
    alarms,
    daysOff,
    RtcAlarm(home, commands, pendingFile: rtcFile),
  );

  /// The report.
  Audit get audit => Audit(home, alarms, daysOff, read: read);

  RingDesk get _desk => RingDesk(
    home,
    RingLoop(commands, home.log, uid: uid, ended: ended),
    () => ensureRing(systemSounds, home.state),
  );

  /// The ring of the morning.
  MorningRing get morning => MorningRing(home, alarms, daysOff, _desk);

  /// The ring of 21:00.
  EveningRing get evening => EveningRing(home, phone, daysOff, _desk);
}

/// Dart does not know the user id.
String _ownUid() {
  final status = File('/proc/self/status').readAsStringSync();
  return RegExp(r'^Uid:\s+(\d+)', multiLine: true).firstMatch(status)![1]!;
}
