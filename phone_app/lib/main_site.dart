/// Entry point of the public browser build (`scripts/build_site_app.sh`).
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wake_alarm_sync/main.dart';
import 'package:wake_alarm_sync/screens/ring_screen.dart';
import 'package:wake_alarm_sync/services/alarm_policy.dart';
import 'package:wake_alarm_sync/services/alarm_scheduler.dart';
import 'package:wake_alarm_sync/services/session_store.dart';
import 'package:wake_alarm_sync/site/beeper.dart';
import 'package:wake_alarm_sync/site/browser_phone.dart';
import 'package:wake_alarm_sync/site/phone_panel.dart';
import 'package:wake_alarm_sync/site/sample_data.dart';
import 'package:wake_alarm_sync/site/site_binding.dart';
import 'package:wake_alarm_sync/ui/theme.dart';

Future<void> main() async {
  SiteBinding();
  final prefs = await SharedPreferences.getInstance();
  await seedSampleData(prefs, DateTime.now());
  final phone = BrowserPhone(prefs: prefs, sendTag: SiteBinding.sendTag)
    ..onScreen = (screen) => unawaited(
      navigatorKey.currentState?.pushNamedAndRemoveUntil(
        screen == PhoneScreen.ring ? kRingRoute : '/',
        (_) => false,
      ),
    );
  SiteBinding.phone = phone;

  final policy = await AlarmPolicy.load();
  await AlarmScheduler().armSchedule(policy.hour, policy.minute);

  final beeper = Beeper();
  Timer.periodic(const Duration(seconds: 1), (_) {
    phone.tick();
    if (phone.ringing) beeper.beep();
  });

  final live = (await SessionStore(prefs: prefs).loadCurrent())?.isActive;
  runApp(
    Listener(
      // Any tap lets the browser play the alarm later.
      onPointerDown: (_) => beeper.unlock(),
      onPointerUp: (_) => beeper.unlock(),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: <Widget>[
            const Expanded(child: WakeAlarmSyncApp()),
            MediaQuery.fromView(
              view: WidgetsBinding.instance.platformDispatcher.views.first,
              child: Theme(
                data: buildAppTheme(),
                child: PhonePanel(phone: phone, beeper: beeper),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  // A reload must not be a way out of a ring or a running morning.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (phone.ringing) {
      phone.onScreen?.call(PhoneScreen.ring);
    } else if (live ?? false) {
      unawaited(navigatorKey.currentState?.pushNamed(kSessionRoute));
    }
  });
}
