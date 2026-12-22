import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wake_alarm_sync/main.dart';
import 'package:wake_alarm_sync/site/browser_phone.dart';
import 'package:wake_alarm_sync/site/sample_data.dart';
import 'package:wake_alarm_sync/site/site_shell.dart';

void main() {
  for (final size in <Size>[const Size(390, 844), const Size(1280, 800)]) {
    testWidgets('lays out at $size', (tester) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      await seedSampleData(prefs, DateTime.now());
      final phone = BrowserPhone(prefs: prefs, sendTag: (_) {});

      await tester.pumpWidget(SiteShell(phone: phone, onTouch: () {}));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Ring now'), findsOneWidget);
      expect(
        tester.getSize(find.byType(WakeAlarmSyncApp)).width,
        size.width.clamp(0, SiteShell.phoneWidth),
      );
    });
  }
}
