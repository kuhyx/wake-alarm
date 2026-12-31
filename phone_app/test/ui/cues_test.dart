/// Tests for cues.dart: CueKind classifier and StatusCue rendering.
library;

import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wake_alarm_sync/services/alarm_publisher.dart';
import 'package:wake_alarm_sync/ui/cues.dart';

void main() {
  group('cueKindOf', () {
    test('empty returns null', () => expect(cueKindOf(''), isNull));

    test('busy ellipsis', () {
      expect(cueKindOf('Syncing…'), equals(CueKind.busy));
      expect(cueKindOf('Syncing...'), equals(CueKind.busy));
    });

    test('error keywords', () {
      const cases = [
        'Error: x',
        'Could not connect',
        'Service unavailable',
        'Connection refused',
        'Not found',
        'Unknown error',
        'Too early to dismiss',
        'not earlier than 07:00',
        'Wrong tag',
        'Failed to sync',
        'Walk too short',
      ];
      for (final c in cases) {
        expect(cueKindOf(c), equals(CueKind.error), reason: c);
      }
    });

    test('ok keywords', () {
      const cases = [
        'Synced ✓',
        'Connected to GitHub',
        'Tag registered',
        'Tag matched',
        'Captured photo',
        'Synced',
        'Alarm Armed',
        'Done',
        'Correct answer',
        'Dismissed',
        'Excused day',
      ];
      for (final c in cases) {
        expect(cueKindOf(c), equals(CueKind.ok), reason: c);
      }
    });

    test('warning keywords', () {
      expect(
        cueKindOf('Connect a sync backend in Settings first.'),
        equals(CueKind.warning),
      );
      expect(cueKindOf('Open Settings to connect'), equals(CueKind.warning));
    });

    test('every offline-first publish line keeps its own cue', () {
      // Each line is built by AlarmPublisher, so a reworded prefix that
      // flips a pending sync to "ok" (or a dead network to "error") fails.
      expect(
        cueKindOf('${armedFor(8, 0)}Connect a sync backend in Settings first.'),
        equals(CueKind.warning),
      );
      expect(
        cueKindOf('${armedFor(8, 0)}Saved locally — will sync to PC. Error: x'),
        equals(CueKind.warning),
      );
      expect(
        cueKindOf('${armedFor(8, 0)}Waiting for first sync — Error: x'),
        equals(CueKind.warning),
      );
      expect(
        cueKindOf('${armedFor(8, 0)}Sync store unavailable — reopen the app.'),
        equals(CueKind.error),
      );
      expect(cueKindOf(syncedStatus(8, 0)), equals(CueKind.ok));
    });

    test('default info', () {
      expect(cueKindOf('hello'), equals(CueKind.info));
      expect(cueKindOf('Syncing now'), equals(CueKind.info));
    });
  });

  group('StatusCue', () {
    testWidgets('renders no Text', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: StatusCue(semanticLabel: 'Error: x')),
        ),
      );
      expect(find.byType(Text), findsNothing);
    });

    testWidgets('renders error icon for error kind', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: StatusCue(semanticLabel: 'Error: x')),
        ),
      );
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
    });

    testWidgets('renders AppProgress for busy', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: StatusCue(semanticLabel: 'Syncing…')),
        ),
      );
      expect(find.byType(AppProgress), findsOneWidget);
    });

    testWidgets('busy bar keeps its small width when stretched', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [StatusCue(semanticLabel: 'Syncing…')],
            ),
          ),
        ),
      );
      expect(
        tester.getSize(find.byType(AppProgress)).width,
        AppProgress.smallWidth,
      );
    });

    testWidgets('renders SizedBox.shrink for empty label', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: StatusCue(semanticLabel: '')),
        ),
      );
      expect(find.byType(Icon), findsNothing);
      expect(find.byType(AppProgress), findsNothing);
    });

    testWidgets('semanticLabel is reachable via semantics', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: StatusCue(semanticLabel: 'Error: connection failed'),
          ),
        ),
      );

      final handle = tester.ensureSemantics();
      try {
        final semanticsFinder = find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.label?.contains('connection failed') == true,
        );
        final semantics = tester.getSemantics(semanticsFinder);
        expect(semantics.label, contains('connection failed'));
      } finally {
        handle.dispose();
      }
    });

    testWidgets('SpokenLabel wraps child with semantics label', (tester) async {
      const label = 'Close button';
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SpokenLabel(semanticLabel: label, child: Icon(Icons.close)),
          ),
        ),
      );

      final handle = tester.ensureSemantics();
      try {
        final semantics = tester.getSemantics(find.byType(SpokenLabel));
        expect(semantics.label, equals(label));
      } finally {
        handle.dispose();
      }
    });
  });
}
