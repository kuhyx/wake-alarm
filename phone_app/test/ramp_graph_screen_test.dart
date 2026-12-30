import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wake_alarm_sync/main.dart';
import 'package:wake_alarm_sync/screens/home_tiles.dart';
import 'package:wake_alarm_sync/screens/ramp_graph_screen.dart';
import 'package:wake_alarm_sync/screens/ring_screen.dart';
import 'package:wake_alarm_sync/services/alarm_ramp.dart';
import 'package:wake_alarm_sync/services/alarm_scheduler.dart';
import 'package:wake_alarm_sync/services/desktop_pull.dart';
import 'package:wake_alarm_sync/services/platform_layer.dart';
import 'package:wake_alarm_sync/services/ramp_graph_service.dart';

final DateTime _today = DateTime(2026, 11, 10);

Set<String> _earned() => {
  for (
    var d = DateTime(2026, 9, 28);
    d.isBefore(_today);
    d = DateTime(d.year, d.month, d.day + 1)
  )
    if (!isWorkday(d)) rampDateKey(d),
};

RampGraph _graph({Set<String>? earned}) => buildRampGraph(
  now: _today,
  earned: earned ?? _earned(),
  dismiss: {'2026-11-09': 8 * 60 + 30},
);

class _FakePull extends DesktopPull {
  _FakePull(this.status) : super(clientId: 'x');

  DesktopSyncStatus status;
  int pulls = 0;

  @override
  Future<DesktopSyncStatus> pull() async {
    pulls++;
    return status;
  }
}

Future<void> _pump(
  WidgetTester tester,
  Size size, {
  RampGraph? graph,
  PlatformLayer layer = PlatformLayer.android,
  DesktopPull? pull,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final g = graph ?? _graph();
  await tester.pumpWidget(
    MaterialApp(
      theme: buildDarkTheme(),
      home: RampGraphScreen(layer: layer, pull: pull, load: (_) async => g),
    ),
  );
  await tester.pumpAndSettle();
}

String _text(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

void main() {
  for (final (name, size) in [
    ('phone', const Size(411, 914)),
    ('desktop 1200x800', const Size(1200, 800)),
  ]) {
    testWidgets('smoke at $name: chart, legend, caption, no overflow', (
      tester,
    ) async {
      await _pump(tester, size);
      expect(find.byKey(const Key('ramp-chart')), findsOneWidget);
      expect(find.text('× missed'), findsOneWidget);
      expect(_text(tester, 'ramp-caption'), contains(' d'));
      expect(_text(tester, 'ramp-pace'), endsWith('%'));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('tap shows the nearest day and its ring time', (tester) async {
    await _pump(tester, const Size(1200, 800));
    final chart = tester.getRect(find.byKey(const Key('ramp-chart')));
    // The plot's left edge is the first day (2026-09-25, 08:00).
    await tester.tapAt(Offset(chart.left + 44, chart.center.dy));
    await tester.pump();
    expect(_text(tester, 'ramp-readout'), '2026-09-25 · 08:00');
  });

  testWidgets('mouse hover selects a day too', (tester) async {
    await _pump(tester, const Size(1200, 800));
    final chart = tester.getRect(find.byKey(const Key('ramp-chart')));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(Offset(chart.left + 44, chart.center.dy));
    await tester.pump();
    expect(_text(tester, 'ramp-readout'), startsWith('2026-09-25'));
  });

  testWidgets('Expand runs the x-axis to the floor date', (tester) async {
    final g = _graph();
    await _pump(tester, const Size(1200, 800), graph: g);
    final chart = tester.getRect(find.byKey(const Key('ramp-chart')));
    final right = Offset(chart.right - 9, chart.center.dy);
    await tester.tapAt(right);
    await tester.pump();
    final short = _text(tester, 'ramp-readout');
    await tester.tap(find.byKey(const Key('ramp-expand')));
    await tester.pumpAndSettle();
    await tester.tapAt(right);
    await tester.pump();
    final long = _text(tester, 'ramp-readout');
    expect(short, isNot(long));
    expect(long, contains(rampFloorLabel));
    expect(
      _text(tester, 'ramp-caption'),
      contains(rampDateKey(g.forecast.floorDate!)),
    );
  });

  testWidgets('dismiss chip is off on every visit', (tester) async {
    await _pump(tester, const Size(411, 914));
    final chip = tester.widget<FilterChip>(
      find.byKey(const Key('ramp-dismiss')),
    );
    expect(chip.selected, isFalse);
    await tester.tap(find.byKey(const Key('ramp-dismiss')));
    await tester.pump();
    expect(
      tester.widget<FilterChip>(find.byKey(const Key('ramp-dismiss'))).selected,
      isTrue,
    );
  });

  testWidgets('a stalled ramp says no projection', (tester) async {
    await _pump(tester, const Size(411, 914), graph: _graph(earned: {}));
    expect(_text(tester, 'ramp-caption'), 'Stalled');
  });

  group('desktop', () {
    for (final (status, text) in [
      (DesktopSyncStatus.notConfigured, 'Unconfigured'),
      (DesktopSyncStatus.signedOut, 'Google'),
      (DesktopSyncStatus.locked, 'Locked'),
      (DesktopSyncStatus.notSynced, 'Unsynced'),
    ]) {
      testWidgets('${status.name} shows "$text", not an empty chart', (
        tester,
      ) async {
        await _pump(
          tester,
          const Size(1200, 800),
          layer: PlatformLayer.desktop,
          pull: _FakePull(status),
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('ramp-gate')),
            matching: find.text(text),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const Key('ramp-chart')), findsNothing);
      });
    }

    testWidgets('locked opens the unlock dialog by itself, once', (
      tester,
    ) async {
      await _pump(
        tester,
        const Size(1200, 800),
        layer: PlatformLayer.desktop,
        pull: _FakePull(DesktopSyncStatus.locked),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('retry pulls again and then draws', (tester) async {
      final pull = _FakePull(DesktopSyncStatus.notSynced);
      await _pump(
        tester,
        const Size(1200, 800),
        layer: PlatformLayer.desktop,
        pull: pull,
      );
      pull.status = DesktopSyncStatus.synced;
      await tester.tap(find.byKey(const Key('ramp-retry')));
      await tester.pumpAndSettle();
      expect(pull.pulls, 2);
      expect(find.byKey(const Key('ramp-chart')), findsOneWidget);
    });

    testWidgets('desktop app makes no alarm call and has no alarm route', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel(AlarmScheduler.channelName),
            (call) async {
              calls.add(call);
              return null;
            },
          );
      tester.view
        ..physicalSize = const Size(1200, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      try {
        expect(PlatformLayer.current, PlatformLayer.desktop);
        final scheduler = PlatformLayer.current.scheduler();
        await scheduler.armSchedule(7, 0);
        await scheduler.ringNow();
        await tester.pumpWidget(
          const WakeAlarmSyncApp(layer: PlatformLayer.desktop),
        );
        await tester.pumpAndSettle();
        expect(find.byType(RampGraphScreen), findsOneWidget);
        navigatorKey.currentState!.pushNamed<void>(kRingRoute).ignore();
        await tester.pumpAndSettle();
        expect(find.byType(RingScreen), findsNothing);
        expect(find.byType(RampGraphScreen), findsWidgets);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
      expect(calls, isEmpty);
    });
  });

  testWidgets('home tile opens the ramp graph screen', (tester) async {
    tester.view
      ..physicalSize = const Size(411, 914)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDarkTheme(),
        home: const Scaffold(body: HomeTiles(syncEpoch: 0, busy: false)),
      ),
    );
    await tester.tap(find.byKey(const Key('home-tile-graph')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(RampGraphScreen), findsOneWidget);
  });
}
