import 'package:material_ui/material_ui.dart';
import 'package:wake_alarm_sync/services/session_tag_input.dart';

/// Shown on the desk leg: the next new tag tapped becomes the desk tag.
class DeskTagButton extends StatefulWidget {
  /// Creates the button driving [input].
  const DeskTagButton({required this.input, super.key});

  /// Told to take the next new tag as the desk tag.
  final SessionTagInput input;

  @override
  State<DeskTagButton> createState() => _DeskTagButtonState();
}

class _DeskTagButtonState extends State<DeskTagButton> {
  @override
  Widget build(BuildContext context) {
    final waiting = widget.input.waiting;
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: FilledButton(
        key: const Key('session-replace-desk-tag'),
        onPressed: waiting
            ? null
            : () => setState(() => widget.input.waiting = true),
        child: waiting
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  semanticsLabel: 'Tap the new desk tag against the phone',
                ),
              )
            : const Icon(
                Icons.refresh,
                semanticLabel: 'Replace a broken desk tag',
              ),
      ),
    );
  }
}
