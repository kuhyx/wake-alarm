/// What each event said last, kept from run to run.
///
/// The jobs run each minute or each quarter of an hour; a decision goes to the
/// log once, not at each run.
library;

import 'package:wake_alarm_pc/src/base/state_file.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';

/// The last value under each name.
class EventMemory {
  /// Creates it.
  const new(this.home);

  /// The file and the log.
  final WakeHome home;

  StateFile get _file =>
      StateFile(home, home.eventState, what: 'the event state');

  Map<String, Object?> _read() =>
      _file.read()..removeWhere((_, value) => value is! String);

  /// What was last kept under [name].
  String? last(String name) => _read()[name] as String?;

  /// Keeps [value] under [name]; null forgets it.
  void keep(String name, String? value) {
    final state = _read();
    if (state[name] == value) return;
    if (value == null) {
      state.remove(name);
    } else {
      state[name] = value;
    }
    _file.write(state, indent: null, sortKeys: true);
  }

  /// Logs the event [name] only when [key] is not what it was; whether it did.
  bool logChange(
    String name,
    String key,
    String message, [
    Map<String, Object?> fields = const {},
  ]) {
    if (last(name) == key) return false;
    home.log.event(name, message, fields);
    keep(name, key);
    return true;
  }
}
