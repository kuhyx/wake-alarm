/// The app with the stand-in strip under it.
library;

import 'package:material_ui/material_ui.dart';
import 'package:wake_alarm_sync/main.dart';
import 'package:wake_alarm_sync/site/browser_phone.dart';
import 'package:wake_alarm_sync/site/phone_panel.dart';
import 'package:wake_alarm_sync/site/site_binding.dart';
import 'package:wake_alarm_sync/ui/theme.dart';

/// Root widget of the browser build.
class SiteShell extends StatelessWidget {
  /// Creates the shell; [onTouch] runs on every tap, so sound may start.
  const SiteShell({required this.phone, required this.onTouch, super.key});

  /// The stand-in phone.
  final BrowserPhone phone;

  /// Called on each touch of the page.
  final VoidCallback onTouch;

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => onTouch(),
    onPointerUp: (_) {
      SiteBinding.touched = true;
      onTouch();
    },
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        children: <Widget>[
          const Expanded(child: WakeAlarmSyncApp()),
          MediaQuery.fromView(
            view: View.of(context),
            child: Theme(
              data: buildAppTheme(),
              child: PhonePanel(phone: phone),
            ),
          ),
        ],
      ),
    ),
  );
}
