/// Times as text, in the zone of this PC.
library;

/// [moment] with its offset, as `2027-01-01T15:45:45.250000+01:00`.
String localIso(DateTime moment) {
  final local = moment.toLocal();
  final offset = local.timeZoneOffset;
  final minutes = offset.inMinutes.abs();
  String two(int number) => '$number'.padLeft(2, '0');
  final micros = local.millisecond * 1000 + local.microsecond;
  return [
    '${local.year}'.padLeft(4, '0'),
    '-${two(local.month)}-${two(local.day)}T${two(local.hour)}',
    ':${two(local.minute)}:${two(local.second)}',
    if (micros != 0) '.${'$micros'.padLeft(6, '0')}',
    if (offset.isNegative) '-' else '+',
    '${two(minutes ~/ 60)}:${two(minutes % 60)}',
  ].join();
}
