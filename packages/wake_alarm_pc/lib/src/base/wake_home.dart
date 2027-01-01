/// Where the files are and what the clock says, for every part of the PC side.
library;

import 'dart:io';

import 'package:gatelock/gatelock.dart';
import 'package:python_compat/python_compat.dart';
import 'package:wake_alarm_pc/src/base/wake_log.dart';

/// The files of wake_alarm under one home folder, with clock, key and log.
class WakeHome {
  /// Creates it; tests pass folders of their own and a clock that stands.
  new(
    this.home, {
    required this.code,
    this.clock = DateTime.now,
    WakeLog? log,
    File? keyFile,
  }) : log = log ?? WakeLog.stderrOnly(clock) {
    integrity = LogIntegrity(keyFile: keyFile, warn: this.log.warn);
  }

  /// The home folder of who runs this.
  final String home;

  /// The folder with the Python code: the latch of the trigger lies in it.
  final String code;

  /// The time now.
  final DateTime Function() clock;

  /// Where warnings, notes and events go.
  final WakeLog log;

  /// What signs the entries.
  late final LogIntegrity integrity;

  /// The time now, in local time.
  DateTime now() => clock().toLocal();

  /// Today, in local time: the day the phone means too.
  Day today() => Day.of(now());

  /// Seconds since 1970, as Python counts them.
  double get seconds => secondsOf(clock());

  /// A warning.
  void warn(String message) => log.warn(message);

  /// That the trigger started the morning routine today.
  File get wakeState => File('$code/wake_state.json');

  /// The folder of everything that one morning leaves behind.
  Directory get state => Directory('$home/.local/state/wake_alarm');

  /// The settings of wake_alarm.
  Directory get settings => Directory('$home/.config/wake_alarm');

  /// A GitHub token of our own, for the mirror.
  File get syncConfig => File('${settings.path}/sync.json');

  /// The token that diet_guard keeps for the same store.
  File get sharedToken => File('$home/.config/diet_guard/sync_token');

  /// The last alarm time that was read from the phone.
  File get alarmCache => File('${settings.path}/alarm_cache.json');

  /// The last logs that were read of all devices.
  File get logsCache => File('${settings.path}/synced_logs_cache.json');

  /// How this PC goes down for the night.
  File get pcWake => File('${settings.path}/pc_wake.json');

  /// The morning of today, signed; the other lock apps read it.
  File get morningSession => File('${state.path}/morning_session.json');

  /// What a missed morning costs the next day.
  File get workdayPenalty => File('${state.path}/workday_penalty.json');

  /// The ring of this morning.
  File get fallbackRing => File('${state.path}/fallback_ring.json');

  /// The ring of 21:00.
  File get eveningRing => File('${state.path}/evening_ring.json');

  /// The wake-up of the hardware clock that we set.
  File get rtcArmed => File('${state.path}/rtc_armed.json');

  /// The last value of each event that is logged only when it changes.
  File get eventState => File('${state.path}/event_state.json');

  /// The reports of the audit; outside the repo, as they are personal.
  Directory get incidents => Directory('$home/data/wake-alarm/incidents');

  /// The Firebase project that all programs of the user share.
  File get firebaseConfig => File('$home/.config/crdt-sync/firebase.json');

  /// The sync password that they share.
  File get syncPassword => File('$home/.config/crdt-sync/password');
}

/// Seconds since 1970 of [moment], as Python counts them.
double secondsOf(DateTime moment) => moment.microsecondsSinceEpoch / 1000000;
