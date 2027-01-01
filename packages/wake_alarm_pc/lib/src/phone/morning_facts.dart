/// The weight and the energy of the last morning, for the other programs.
library;

import 'package:wake_alarm_pc/src/phone/phone_log.dart';

/// The weight that the phone published last: `{date, kg}`.
Map<String, Object?>? newestWeight(List<PhoneLog> logs) => newestField(
  logs,
  'latest_weight_kg',
  (value, _) => switch (value) {
    {'date': final String date, 'kg': final num kg} => {
      'date': date,
      'kg': kg.toDouble(),
    },
    _ => null,
  },
);

/// The energy, 1 to 5, that the phone published last: `{date, level}`.
Map<String, Object?>? newestEnergy(List<PhoneLog> logs) => newestField(
  logs,
  'latest_energy',
  (value, _) => switch (value) {
    {'date': final String date, 'level': final int level}
        when level >= 1 && level <= 5 =>
      {'date': date, 'level': level},
    _ => null,
  },
);
