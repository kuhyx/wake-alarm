/// How this PC goes down for the night: `hibernate`, or `poweroff`.
///
/// With `hibernate` the installer lets the power key hibernate, and the
/// hardware clock wakes the PC from that. It is used when nothing else is set.
library;

import 'package:wake_alarm_pc/src/base/state_file.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';

/// The way down in `pc_wake.json`.
String pcWakeMode(WakeHome home) {
  final file = home.pcWake;
  if (!file.existsSync()) return 'hibernate';
  final mode = StateFile(home, file, what: 'the mode').read()['mode'];
  if (mode == 'hibernate' || mode == 'poweroff') return mode! as String;
  home.warn('${file.path} has no known mode ($mode); using hibernate');
  return 'hibernate';
}
