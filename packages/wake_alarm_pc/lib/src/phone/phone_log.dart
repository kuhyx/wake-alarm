/// What one device published: a `crdt_sync` log with the one record `alarm`.
///
/// Each field is a pair of a value and a stamp (HLC), which tells when it was
/// set. Nothing here reads a file or the network.
library;

import 'package:python_compat/python_compat.dart';
import 'package:wake_alarm_pc/src/base/wake_log.dart';

/// The name of a device and the JSON text it published.
typedef Published = (String device, String text);

/// The device of focus-owner. It writes only that WakeAlarm was removed, so it
/// has no alarm, and its writes are not the phone's.
const String focusOwnerDevice = 'focus-owner';

/// The log of one device.
class PhoneLog {
  /// Creates it.
  const new(this.device, this.json);

  /// The name of the device.
  final String device;

  /// The whole log.
  final Map<String, Object?> json;

  Map<String, Object?> get _fields => switch (json['alarm']) {
    {'fields': final Map<String, Object?> fields} => fields,
    _ => const {},
  };

  /// The names of the fields it has.
  Iterable<String> get names => _fields.keys;

  /// The value of [field], or null.
  Object? value(String field) => switch (_fields[field]) {
    [final value, ...] => value,
    _ => null,
  };

  /// When [field] was set; empty, which is before every real stamp, when that
  /// cannot be told.
  String stamp(String field) => switch (_fields[field]) {
    [_, final String stamp, ...] => stamp,
    _ => '',
  };
}

/// The logs that can be read.
List<PhoneLog> phoneLogsOf(List<Published> published, WakeLog log) {
  final logs = <PhoneLog>[];
  for (final (device, text) in published) {
    final json = jsonOrNull(text);
    if (json is Map<String, Object?>) {
      logs.add(PhoneLog(device, json));
    } else {
      log.info('The log of ${pythonReprOf(device)} is not a JSON object');
    }
  }
  return logs;
}

/// [text] as JSON; null when it is not.
Object? jsonOrNull(String text) {
  try {
    return pythonJsonDecode(text);
  } on FormatException {
    return null;
  }
}

/// The instant of [stamp] in seconds since 1970; null when it cannot be told.
///
/// Who asks takes null as good, not as old.
double? secondsOfStamp(String stamp) {
  final end = stamp.indexOf('Z');
  if (end < 0) return null;
  final at = pythonInstantOf(stamp.substring(0, end + 1));
  return at == null || !at.isUtc ? null : at.microsecondsSinceEpoch / 1000000;
}

/// The value of [field] that was set last, of those that [parse] can use.
///
/// Two devices with the same stamp are told apart by name, so that the answer
/// does not change from run to run.
T? newestField<T extends Object>(
  List<PhoneLog> logs,
  String field,
  T? Function(Object? value, String device) parse,
) {
  (String, String, T)? best;
  for (final log in logs) {
    final parsed = parse(log.value(field), log.device);
    if (parsed == null) continue;
    final stamp = log.stamp(field);
    if (best == null || _after(stamp, log.device, best.$1, best.$2)) {
      best = (stamp, log.device, parsed);
    }
  }
  return best?.$3;
}

bool _after(String stamp, String device, String than, String thanDevice) =>
    switch (stamp.compareTo(than)) {
      0 => device.compareTo(thanDevice) > 0,
      final order => order > 0,
    };
