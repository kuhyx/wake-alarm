/// The strip under the app that stands in for the phone's hardware.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wake_alarm_sync/site/browser_phone.dart';
import 'package:wake_alarm_sync/site/sample_data.dart';

/// Buttons for what a browser lacks: NFC tags and steps.
class PhonePanel extends StatelessWidget {
  /// Creates the panel.
  const PhonePanel({required this.phone, super.key});

  /// The stand-in phone.
  final BrowserPhone phone;

  Widget _button(String label, VoidCallback onPressed) =>
      OutlinedButton(onPressed: onPressed, child: Text(label));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: phone,
    builder: (context, _) => AppCard(
      padding: const EdgeInsets.all(8),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            // A live phone counts the steps; an idle one asks for the tab
            // to stay open, with sound after the first tap.
            if (phone.listening || phone.ringing)
              Semantics(
                label: 'Stand-in for NFC tags and walking',
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Icon(Icons.nfc, size: 18),
                    const SizedBox(width: 4),
                    const Icon(Icons.directions_walk, size: 18),
                    const SizedBox(width: 4),
                    Text('${phone.steps}'),
                  ],
                ),
              )
            else
              Semantics(
                label: 'Keep this tab open. Sound works after a tap.',
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(Icons.tab, size: 18),
                    SizedBox(width: 4),
                    Icon(Icons.volume_up, size: 18),
                    SizedBox(width: 4),
                    Text('Demo'),
                  ],
                ),
              ),
            const SizedBox(height: 6),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: <Widget>[
                if (!phone.ringing) _button('Ring', phone.ring),
                if (phone.ringing) _button('Walk +5', () => phone.walk(5)),
                if (phone.listening)
                  for (final tag in siteTags.entries)
                    _button(tag.key, () => phone.sendTag(tag.value)),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
