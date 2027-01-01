// The screens of text_free_test.dart, each held to WCAG 2.2 AAA.
import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:design_system/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wake_alarm_sync/screens/escape_dialog.dart';
import 'package:wake_alarm_sync/screens/github_mirror_screen.dart';
import 'package:wake_alarm_sync/screens/home_body.dart';
import 'package:wake_alarm_sync/screens/home_history_card.dart';
import 'package:wake_alarm_sync/screens/home_location_screen.dart';
import 'package:wake_alarm_sync/screens/room_proof_screen.dart';
import 'package:wake_alarm_sync/screens/session_tags_screen.dart';
import 'package:wake_alarm_sync/screens/settings_screen.dart';
import 'package:wake_alarm_sync/screens/stakes_card.dart';
import 'package:wake_alarm_sync/services/alarm_scheduler.dart';
import 'package:wake_alarm_sync/services/room_proof_settings.dart';
import 'package:wake_alarm_sync/services/session_rules.dart';
import 'package:wake_alarm_sync/services/session_store.dart';
import 'package:wake_alarm_sync/services/session_tag_settings.dart';

import 'fake_code_camera.dart';
import 'fake_enforcement_channel.dart';
import 'text_free_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('settings-type screens', () {
    testWidgets('SettingsScreen holds WCAG AAA', (tester) async {
      phoneView(tester);
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLightTheme(),
          darkTheme: buildDarkTheme(),
          home: SettingsScreen(),
        ),
      );
      await tester.pumpAndSettle();
      await expectWcagAaa(tester);
    });

    testWidgets('HomeBody holds WCAG AAA', (tester) async {
      phoneView(tester);
      FakeEnforcementChannel().install();
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLightTheme(),
          darkTheme: buildDarkTheme(),
          home: AppPage(
            body: HomeBody(
              actions: const [Icon(Icons.settings)],
              time: '07:00',
              baseline: '07:30',
              isOverridden: true,
              busy: false,
              status: 'Synced to PC ✓',
              configured: false,
              onPickEarlier: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await expectWcagAaa(tester);
    });

    testWidgets('RoomProofScreen fresh install holds WCAG AAA', (tester) async {
      phoneView(tester);
      SharedPreferences.setMockInitialValues(<String, Object>{});
      const channel = MethodChannel(AlarmScheduler.channelName);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'startTagRegistration') return true;
            return null;
          });
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLightTheme(),
          darkTheme: buildDarkTheme(),
          home: RoomProofScreen(),
        ),
      );
      await tester.pumpAndSettle();
      await expectWcagAaa(tester);
    });

    testWidgets('RoomProofScreen with tag registered holds WCAG AAA', (
      tester,
    ) async {
      phoneView(tester);
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await RoomProofSettings.saveNfcTagAt(0, '04a2b3c4');
      const channel = MethodChannel(AlarmScheduler.channelName);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'startTagRegistration') return true;
            return null;
          });
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLightTheme(),
          darkTheme: buildDarkTheme(),
          home: RoomProofScreen(),
        ),
      );
      await tester.pumpAndSettle();
      await expectWcagAaa(tester);
    });

    testWidgets('SessionTagsScreen holds WCAG AAA', (tester) async {
      phoneView(tester);
      SharedPreferences.setMockInitialValues(<String, Object>{});
      const channel = MethodChannel(AlarmScheduler.channelName);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'startTagRegistration') return true;
            return null;
          });
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLightTheme(),
          darkTheme: buildDarkTheme(),
          home: SessionTagsScreen(),
        ),
      );
      await tester.pump();
      await tester.pump();
      await expectWcagAaa(tester);
    });

    testWidgets('SessionTagsScreen holds WCAG AAA with a camera on', (
      tester,
    ) async {
      phoneView(tester);
      SharedPreferences.setMockInitialValues(<String, Object>{});
      FakeCodeCamera().install();
      await SessionTagSettings.saveCodeAt(SessionTagSlot.desk, 'code:words');
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLightTheme(),
          darkTheme: buildDarkTheme(),
          home: SessionTagsScreen(),
        ),
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey<String>('scan-code-bathroom')),
      );
      await tester.pump();
      await tester.pump();
      await expectWcagAaa(tester);
    });

    testWidgets('HomeLocationScreen holds WCAG AAA', (tester) async {
      phoneView(tester);
      SharedPreferences.setMockInitialValues(<String, Object>{});
      const channel = MethodChannel(AlarmScheduler.channelName);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => null);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLightTheme(),
          darkTheme: buildDarkTheme(),
          home: HomeLocationScreen(),
        ),
      );
      await tester.pump();
      await tester.pump();
      await expectWcagAaa(tester);
    });

    testWidgets('GitHubMirrorScreen holds WCAG AAA', (tester) async {
      phoneView(tester);
      SharedPreferences.setMockInitialValues(<String, Object>{});
      const channel = MethodChannel(AlarmScheduler.channelName);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => null);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLightTheme(),
          darkTheme: buildDarkTheme(),
          home: const GitHubMirrorScreen(),
        ),
      );
      await tester.pumpAndSettle();
      await expectWcagAaa(tester);
    });

    testWidgets('EscapeDialog holds WCAG AAA', (tester) async {
      phoneView(tester);
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLightTheme(),
          darkTheme: buildDarkTheme(),
          home: Scaffold(
            body: Center(
              child: IconButton(
                key: const Key('open'),
                onPressed: () => showDialog<String>(
                  context: tester.element(find.byKey(const Key('open'))),
                  barrierDismissible: false,
                  builder: (_) => const EscapeDialog(),
                ),
                icon: const Icon(Icons.open_in_new),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('open')));
      await tester.pumpAndSettle();
      await expectWcagAaa(tester);
    });

    testWidgets('HomeHistoryCard holds WCAG AAA', (tester) async {
      phoneView(tester);
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final store = SessionStore();
      for (var day = 1; day <= 9; day++) {
        await store.archive(
          SessionRules.start(
            now: DateTime(2026, 9, day, 8),
            tags: const SessionTagSettings(),
            nfcAvailable: false,
          )..weightKg = 70.0 + day,
        );
      }
      // As the home tile shows it: a scrolling bottom sheet.
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLightTheme(),
          darkTheme: buildDarkTheme(),
          home: Scaffold(body: SingleChildScrollView(child: HomeHistoryCard())),
        ),
      );
      await tester.pump();
      await expectWcagAaa(tester);
    });

    testWidgets('StakesCard holds WCAG AAA', (tester) async {
      phoneView(tester);
      SharedPreferences.setMockInitialValues(<String, Object>{});
      FakeEnforcementChannel()
        ..install()
        ..state = nativeState(streak: 1, lockedThrough: '2026-10-02');
      final thursday = DateTime(2026, 10, 1, 6, 50);
      var escaped = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLightTheme(),
          darkTheme: buildDarkTheme(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: StakesCard(
                now: () => thursday,
                nextAlarm: () async => (hour: 6, minute: 59),
                onEscaped: () => escaped++,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await expectWcagAaa(tester);
    });
  });
}
