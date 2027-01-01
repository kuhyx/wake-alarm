/// A home folder that both versions use.
library;

import 'dart:io';

import 'package:wake_alarm_pc/src/base/wake_home.dart';
import 'package:wake_alarm_pc/src/base/wake_log.dart';

/// A Friday in winter, 07:30:15 in Warsaw.
final DateTime friday = DateTime(2026, 12, 18, 7, 30, 15, 250);

/// The key of the tests.
const String testKey = 'a key for tests';

/// A new home folder; the twin finds its key under `key`.
WakeHome twinHome(
  Directory folder, {
  DateTime? now,
  List<String>? journal,
  String component = 'test',
}) {
  final at = now ?? friday;
  final key = File('${folder.path}/key')..writeAsStringSync(testKey);
  final code = Directory('${folder.path}/code')..createSync();
  return WakeHome(
    folder.path,
    code: code.path,
    clock: () => at,
    keyFile: key,
    log: WakeLog(
      component,
      folder: Directory('${folder.path}/.local/state/wake_alarm'),
      clock: () => at,
      journal: (line) => journal?.add(line),
    ),
  );
}

/// Points the twin at the key and the latch of [home].
String twinSetup(WakeHome home) =>
    '''
import json, logging, pathlib, sys
import gatelock.log_integrity as _li
_li.DEFAULT_HMAC_KEY_FILE = pathlib.Path('${home.home}/key')
import wake_alarm._constants as _c
_c.WAKE_STATE_FILE = pathlib.Path('${home.wakeState.path}')
''';
