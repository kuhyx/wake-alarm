/// The app with the stand-in strip under it.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wake_alarm_sync/main.dart';
import 'package:wake_alarm_sync/site/browser_phone.dart';
import 'package:wake_alarm_sync/site/phone_panel.dart';
import 'package:wake_alarm_sync/site/site_binding.dart';

/// Root widget of the browser build.
class SiteShell extends StatelessWidget {
  /// Creates the shell; [onTouch] runs on every tap, so sound may start.
  const SiteShell({required this.phone, required this.onTouch, super.key});

  /// The stand-in phone.
  final BrowserPhone phone;

  /// Widest the app is drawn; wider windows leave the sides empty.
  static const double phoneWidth = 480;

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
      // Nothing above the app knows light from dark: ask the view.
      child: MediaQuery.fromView(
        view: View.of(context),
        child: Builder(builder: _page),
      ),
    ),
  );

  Widget _page(BuildContext context) {
    final theme = MediaQuery.platformBrightnessOf(context) == Brightness.dark
        ? buildDarkTheme()
        : buildLightTheme();
    return ColoredBox(
      color: theme.scaffoldBackgroundColor,
      // The app is laid out for a phone: a wide window gets it centred.
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: phoneWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Expanded(child: WakeAlarmSyncApp()),
              Theme(
                data: theme,
                child: PhonePanel(phone: phone),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
