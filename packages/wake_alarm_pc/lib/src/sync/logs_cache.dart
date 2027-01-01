/// The logs that were read last, for who wants to show a value offline.
///
/// The alarm and the ring do not ask here: they must see that a read failed.
library;

import 'package:wake_alarm_pc/src/base/state_file.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';
import 'package:wake_alarm_pc/src/phone/phone_log.dart';

/// Keeps the logs of all devices.
class LogsCache {
  /// Creates it.
  const new(this.home);

  /// The file and the warnings.
  final WakeHome home;

  StateFile get _file =>
      StateFile(home, home.logsCache, what: 'the cache of the synced logs');

  /// Keeps [published]. A failure is a warning, as the read itself worked.
  void write(List<Published> published) => _file.write({
    'logs': [
      for (final (device, text) in published) [device, text],
    ],
  });

  /// The logs; null when there are none.
  List<Published>? read() {
    final logs = _file.read()['logs'];
    if (logs is! List<Object?>) return null;
    final pairs = [
      for (final pair in logs)
        if (pair case [final String device, final String text]) (device, text),
    ];
    return pairs.isEmpty ? null : pairs;
  }
}
