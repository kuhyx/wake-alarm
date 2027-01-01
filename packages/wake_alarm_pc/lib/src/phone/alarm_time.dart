/// The time of the alarm, as the phone published it.
library;

import 'package:python_compat/python_compat.dart';
import 'package:wake_alarm_pc/src/base/wake_log.dart';
import 'package:wake_alarm_pc/src/phone/phone_log.dart';

/// An alarm of a device and when it was set, in seconds since 1970; null when
/// that cannot be told.
typedef PublishedAlarm = ({int hour, int minute, double? setAt});

const String _hour = 'alarm_hour';
const String _minute = 'alarm_minute';

/// Whether this is a time of a day. A broken log must not become a fire time.
bool isClock(int hour, int minute) =>
    hour >= 0 && hour <= 23 && minute >= 0 && minute <= 59;

/// The alarm in the one log [text]; null, with a warning, when it has none.
(int, int)? alarmIn(String text, WakeLog log) {
  final json = jsonOrNull(text);
  if (json is! Map<String, Object?>) {
    log.warn('The synced alarm is not a JSON object');
    return null;
  }
  final phone = PhoneLog('', json);
  final (hour, minute) = (phone.value(_hour), phone.value(_minute));
  if (hour is! int || minute is! int) {
    log.warn('The synced alarm has no hour and minute');
    return null;
  }
  if (isClock(hour, minute)) return (hour, minute);
  log.warn('The synced alarm is no time of a day: $hour:$minute');
  return null;
}

/// The alarm that was set last on any device; null when there is none.
PublishedAlarm? newestAlarm(List<Published> published, WakeLog log) {
  (String, String, (int, int))? best;
  for (final (device, text) in published) {
    if (device == focusOwnerDevice) continue;
    final alarm = alarmIn(text, log);
    if (alarm == null) {
      log.info('No alarm in the log of ${pythonReprOf(device)}');
      continue;
    }
    final json = jsonOrNull(text)! as Map<String, Object?>;
    final stamp = PhoneLog(device, json).stamp(_hour);
    final order = best == null ? 1 : stamp.compareTo(best.$1);
    if (order > 0 || (order == 0 && device.compareTo(best!.$2) > 0)) {
      best = (stamp, device, alarm);
    }
  }
  if (best == null) return null;
  final (stamp, device, (hour, minute)) = best;
  log.info(
    'The alarm is from ${pythonReprOf(device)} '
    '(stamp ${stamp.isEmpty ? 'none' : stamp})',
  );
  return (hour: hour, minute: minute, setAt: secondsOfStamp(stamp));
}
