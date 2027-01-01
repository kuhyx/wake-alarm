/// The signed record that the trigger already fired today.
///
/// The trigger runs each minute and may fire for a whole hour. Without this
/// record it would start the workout lock again each time he finished it.
library;

import 'package:wake_alarm_pc/src/base/state_file.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';

/// Reads and writes the record of [home].
class TriggerLatch {
  /// Creates it.
  const new(this.home);

  /// The file, the clock and the key.
  final WakeHome home;

  StateFile get _file =>
      StateFile(home, home.wakeState, what: 'the wake state');

  // In UTC, as the Python twin writes it.
  String get _today => home.clock().toUtc().toIso8601String().substring(0, 10);

  /// Records that the morning routine started at [firedAt]; false when that
  /// fails. Without a key the record is not signed, and counts for nothing.
  bool save(String firedAt) {
    final entry = <String, Object?>{'date': _today, 'fired_at': firedAt};
    final signature = home.integrity.sign(entry);
    if (signature == null) home.warn('No key: the wake state is not signed');
    return _file.write({...entry, 'hmac': ?signature});
  }

  /// Whether the morning routine already started today.
  bool get firedToday {
    final state = _file.read();
    if (state['date'] != _today || state['fired_at'] == null) return false;
    if (home.integrity.verify(state)) return true;
    home.warn('The sign of the wake state is wrong');
    return false;
  }
}
