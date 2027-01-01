/// The alarm of the hardware clock, which wakes this PC.
///
/// It holds only one. What we set is written down, so that we never clear one
/// that someone else set.
library;

import 'dart:io';

import 'package:wake_alarm_pc/src/base/state_file.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';
import 'package:wake_alarm_pc/src/ring/commands.dart';

/// An alarm we set: its time in seconds since 1970, and for which morning.
typedef ArmedRecord = ({int epoch, String target});

// rtcwake moves the time by the offset between the two clocks.
const _slack = 60;

/// Reads, sets and clears it.
class RtcAlarm {
  /// Creates it; tests pass a [pendingFile] of their own.
  new(this.home, this.commands, {File? pendingFile})
    : _pendingFile = pendingFile ?? File('/sys/class/rtc/rtc0/wakealarm');

  /// The record and the log.
  final WakeHome home;

  /// What runs `rtcwake`.
  final Commands commands;

  final File _pendingFile;

  StateFile get _file =>
      StateFile(home, home.rtcArmed, what: 'the record of the clock');

  /// The alarm that the clock holds now.
  int? get pending {
    try {
      return int.tryParse(_pendingFile.readAsStringSync().trim());
    } on FileSystemException {
      return null;
    }
  }

  /// What we set last.
  ArmedRecord? get record => switch (_file.read()) {
    {'epoch': final int epoch} && final json => (
      epoch: epoch,
      target: switch (json['target_date']) {
        final String target => target,
        _ => '',
      },
    ),
    _ => null,
  };

  /// Whether the clock holds the alarm for [epoch].
  bool holds(int epoch) {
    final at = pending;
    return at != null && (at - epoch).abs() <= _slack;
  }

  /// Sets it for [epoch], if it is not; whether it is set, and more.
  Future<(bool, String)> arm(int epoch, String target) async {
    final (ok, said) = holds(epoch)
        ? (true, 'already set')
        : await _rtcwake(['-m', 'no', '-t', '$epoch']);
    if (ok) {
      _file.write({'epoch': epoch, 'target_date': target}, indent: null);
    }
    return (ok, said);
  }

  /// Clears [ours]; whether it did, and more. One that is not there any more
  /// (it rang, or another took its place) is only forgotten: then null.
  Future<(bool, String)?> disarm(ArmedRecord ours) async {
    if (!holds(ours.epoch)) {
      _forget();
      return null;
    }
    final result = await _rtcwake(['-m', 'disable']);
    if (result.$1) _forget();
    return result;
  }

  Future<(bool, String)> _rtcwake(List<String> words) =>
      commands.run(['sudo', '-n', '/usr/sbin/rtcwake', ...words]);

  void _forget() {
    try {
      home.rtcArmed.deleteSync();
    } on FileSystemException catch (error) {
      home.warn('The record of the clock was NOT deleted: $error');
    }
  }
}
