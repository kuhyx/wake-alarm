// The screens of text_free_sync_test.dart, each held to WCAG 2.2 AAA.
import 'package:design_system/design_system.dart';
import 'package:design_system/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sync_settings_ui/sync_settings_ui.dart';

import 'text_free_support.dart';

/// The Settings sync row opens the shared `sync_settings_ui` screen; it is
/// part of what kuhy sees, so the textgate guard covers it too.
Widget _syncScreen({required bool googleAvailable}) => MaterialApp(
  theme: buildLightTheme(),
  darkTheme: buildDarkTheme(),
  home: SyncSettingsScreen(
    accountLoader: () async => null,
    accountSaver: (_) async {},
    accountClearer: () async {},
    sessionProbe: () async => false,
    firebaseFactory: () async => null,
    googleFirebaseFactory: () async => null,
    googleAvailable: googleAvailable,
  ),
);

void main() {
  for (final google in [true, false]) {
    testWidgets('SyncSettingsScreen (google: $google) holds WCAG AAA', (
      tester,
    ) async {
      phoneView(tester);
      await tester.pumpWidget(_syncScreen(googleAvailable: google));
      await tester.pumpAndSettle();
      await expectWcagAaa(tester);
    });
  }

  testWidgets('SyncSettingsScreen expanded password form holds WCAG AAA', (
    tester,
  ) async {
    phoneView(tester);
    await tester.pumpWidget(_syncScreen(googleAvailable: false));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ExpansionTile));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsWidgets);
    await expectWcagAaa(tester);
  });
}
