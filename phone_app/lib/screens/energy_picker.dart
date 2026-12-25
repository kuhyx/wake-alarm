import 'package:material_ui/material_ui.dart';
import 'package:wake_alarm_sync/services/weight_entry.dart';

/// Five chips, 1 to 5: the morning's energy, tapped next to the weigh-in.
///
/// Chips rather than a field because a rating is a tap, not a number to
/// type. The selected chip is the shared gold one; `scripts/emu_screen.py`
/// still finds the submit button, as the tallest band of gold on the screen.
class EnergyPicker extends StatelessWidget {
  /// Creates the picker; [selected] is null until a chip is tapped.
  const EnergyPicker({
    required this.selected,
    required this.onSelect,
    super.key,
  });

  /// The chosen level, or null.
  final int? selected;

  /// Called with the tapped level.
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const Row(
          children: <Widget>[
            Icon(Icons.bolt, semanticLabel: 'Energy'),
            SizedBox(width: 8),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            for (var level = minEnergy; level <= maxEnergy; level++)
              ChoiceChip(
                label: Text('$level'),
                selected: selected == level,
                showCheckmark: false,
                onSelected: (_) => onSelect(level),
              ),
          ],
        ),
      ],
    );
  }
}
