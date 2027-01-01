import 'dart:async';

import 'package:wake_alarm_sync/services/ramp_lost_days.dart';

/// Every test starts with no free or sick day behind the ramp: the real pools
/// are files, which a widget test's fake clock never finishes reading (and
/// which, on this machine, could be someone's real days).
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  lostDaysReader = () async => <String>{};
  await testMain();
}
