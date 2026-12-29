import 'package:material_ui/material_ui.dart';
import 'package:wake_alarm_sync/services/desk_tag_swap.dart';

/// Shown on the desk leg: the next new tag tapped becomes the desk tag.
class DeskTagButton extends StatefulWidget {
  /// Creates the button driving [swap].
  const DeskTagButton({required this.swap, super.key});

  /// The swap this button starts.
  final DeskTagSwap swap;

  @override
  State<DeskTagButton> createState() => _DeskTagButtonState();
}

class _DeskTagButtonState extends State<DeskTagButton> {
  @override
  Widget build(BuildContext context) {
    final waiting = widget.swap.waiting;
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: FilledButton(
        key: const Key('session-replace-desk-tag'),
        onPressed: waiting
            ? null
            : () => setState(() => widget.swap.waiting = true),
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
