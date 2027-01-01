import 'dart:io';

import 'package:wake_alarm_pc/src/cli/parts.dart';
import 'package:wake_alarm_pc/src/cli/wake_runner.dart';

/// The command line of wake_alarm: `wake_alarm trigger`, `fallback --tick`, ...
Future<void> main(List<String> arguments) async {
  final user = Platform.environment['HOME'] ?? '/';
  final code = await runWake(
    arguments,
    (component) => WakeParts.real(user, component: component),
  );
  await stdout.flush();
  await stderr.flush();
  // A ring listens for signals, which would keep the program alive.
  exit(code);
}
