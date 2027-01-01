/// Files that the other lock apps believe only with a good signature.
library;

import 'dart:io';

import 'package:wake_alarm_pc/src/base/state_file.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';

/// Signs [body] and writes it to [file]; false, with a warning, if it fails.
bool writeSigned(
  WakeHome home,
  File file,
  Map<String, Object?> body, {
  required String what,
}) {
  final signature = home.integrity.sign(body);
  if (signature == null) home.warn('No key: $what is written unsigned');
  return StateFile(home, file, what: what).write({...body, 'hmac': ?signature});
}

/// The body of [file] when its signature is good; null, with a warning unless
/// it is missing, when not.
Map<String, Object?>? readSigned(
  WakeHome home,
  File file, {
  required String what,
}) {
  final body = StateFile(home, file, what: what).read();
  if (body.isEmpty) return null;
  if (home.integrity.verify(body)) return body;
  home.warn('The signature of $what is wrong');
  return null;
}
