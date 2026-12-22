/// The strip under the app that stands in for the phone's hardware.
library;

import 'package:material_ui/material_ui.dart';
import 'package:wake_alarm_sync/site/beeper.dart';
import 'package:wake_alarm_sync/site/browser_phone.dart';
import 'package:wake_alarm_sync/site/sample_data.dart';

/// Buttons for what a browser lacks: sound permission, NFC tags and steps.
class PhonePanel extends StatelessWidget {
  /// Creates the panel.
  const PhonePanel({required this.phone, required this.beeper, super.key});

  /// The stand-in phone.
  final BrowserPhone phone;

  /// The alarm tone.
  final Beeper beeper;

  Widget _button(String label, VoidCallback onPressed) => OutlinedButton(
    style: OutlinedButton.styleFrom(minimumSize: const Size(48, 44)),
    onPressed: onPressed,
    child: Text(label),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: phone,
    builder: (context, _) => Material(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                phone.listening || phone.ringing
                    ? 'Stand-in for NFC tags and walking · ${phone.steps} steps'
                    : 'Browser demo · keep this tab open for the alarm',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 6),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: <Widget>[
                  if (!phone.ringing) _button('Ring now', phone.ring),
                  if (!beeper.unlocked) _button('Sound on', () {}),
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
    ),
  );
}
