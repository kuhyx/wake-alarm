/// Tests for the motion tokens and the app route.
library;

import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wake_alarm_sync/ui/motion_route.dart';

Future<Duration> _routeDuration(WidgetTester t, {required bool off}) async {
  late Duration d;
  await t.pumpWidget(
    MediaQuery(
      data: MediaQueryData(disableAnimations: off),
      child: Builder(
        builder: (context) {
          d = appRoute<void>(
            context,
            (_) => const SizedBox(),
          ).transitionDuration;
          return const SizedBox();
        },
      ),
    ),
  );
  return d;
}

void main() {
  testWidgets('route is slow, instant under disableAnimations', (t) async {
    expect(await _routeDuration(t, off: false), AppDuration.slow);
    expect(await _routeDuration(t, off: true), Duration.zero);
  });
}
