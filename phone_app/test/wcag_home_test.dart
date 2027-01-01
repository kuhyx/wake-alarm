// The home screen, what opens from it, and the ramp graph, each held to
// WCAG 2.2 AAA.
import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:design_system/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:github_device_auth/github_device_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wake_alarm_sync/screens/home_screen.dart';
import 'package:wake_alarm_sync/screens/ramp_graph_screen.dart';
import 'package:wake_alarm_sync/services/alarm_ramp.dart';
import 'package:wake_alarm_sync/services/desktop_pull.dart';
import 'package:wake_alarm_sync/services/platform_layer.dart';
import 'package:wake_alarm_sync/services/ramp_graph_service.dart';

import 'fake_enforcement_channel.dart';
import 'text_free_support.dart';

final DateTime _today = DateTime(2026, 11, 10);

RampGraph _graph() => buildRampGraph(
  now: _today,
  earned: {
    for (
      var d = DateTime(2026, 9, 28);
      d.isBefore(_today);
      d = DateTime(d.year, d.month, d.day + 1)
    )
      if (!isWorkday(d)) rampDateKey(d),
  },
  dismiss: {'2026-11-09': 8 * 60 + 30},
);

class _FakePull extends DesktopPull {
  _FakePull(this.status) : super(clientId: 'x');

  final DesktopSyncStatus status;

  @override
  Future<DesktopSyncStatus> pull() async => status;
}

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  // False for a screen with a spinner, which never settles.
  bool settle = true,
}) async {
  phoneView(tester);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildLightTheme(),
      darkTheme: buildDarkTheme(),
      home: home,
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    FakeEnforcementChannel().install();
  });

  testWidgets('HomeScreen holds WCAG AAA', (tester) async {
    await _pump(tester, const HomeScreen());
    await expectWcagAaa(tester);
  });

  for (final tile in ['stakes', 'history']) {
    testWidgets('the empty $tile sheet holds WCAG AAA', (tester) async {
      await _pump(tester, const HomeScreen());
      await tester.tap(find.byKey(Key('home-tile-$tile')));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      await expectWcagAaa(tester);
    });
  }

  testWidgets('the earlier-time picker holds WCAG AAA', (tester) async {
    await _pump(tester, const HomeScreen());
    await tester.tap(find.byIcon(Icons.arrow_upward));
    await tester.pumpAndSettle();
    expect(find.byType(TimePickerDialog), findsOneWidget);
    await expectWcagAaa(tester);
  });

  testWidgets('the GitHub code dialog holds WCAG AAA', (tester) async {
    await _pump(
      tester,
      DeviceCodeDialog(
        device: const DeviceCodeResponse(
          deviceCode: 'device',
          userCode: 'ABCD-1234',
          verificationUri: 'https://github.com/login/device',
          interval: 5,
          expiresIn: 900,
        ),
        // The poll never starts: no request leaves the test.
        auth: GitHubDeviceAuth(
          clientId: 'x',
          delay: (_) => Completer<void>().future,
        ),
      ),
      settle: false,
    );
    await expectWcagAaa(tester);
  });

  testWidgets('the ramp graph holds WCAG AAA', (tester) async {
    await _pump(
      tester,
      RampGraphScreen(
        layer: PlatformLayer.android,
        load: (_) async => _graph(),
      ),
    );
    await expectWcagAaa(tester);
  });

  testWidgets('the ramp graph error holds WCAG AAA', (tester) async {
    await _pump(
      tester,
      RampGraphScreen(
        layer: PlatformLayer.android,
        load: (_) async => throw StateError('no store'),
      ),
    );
    await expectWcagAaa(tester);
  });

  for (final status in DesktopSyncStatus.values) {
    testWidgets('the desktop ramp graph, ${status.name}, holds WCAG AAA', (
      tester,
    ) async {
      await _pump(
        tester,
        RampGraphScreen(
          layer: PlatformLayer.desktop,
          pull: _FakePull(status),
          load: (_) async => _graph(),
        ),
      );
      await expectWcagAaa(tester);
    });
  }
}
