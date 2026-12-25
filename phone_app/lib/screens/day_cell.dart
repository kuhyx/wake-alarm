import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// One day box: renders the state it is handed and reports taps.
class DayCell extends StatelessWidget {
  /// Creates a cell for [day] of the month.
  const DayCell({
    required this.day,
    required this.isMarked,
    required this.isWorkday,
    required this.isPast,
    required this.markColor,
    required this.onTap,
    this.badge = false,
    super.key,
  });

  /// Whether a small dot sits under the number.
  final bool badge;

  /// The day of the month, as shown in the box.
  final int day;

  /// Whether this date is marked in the pool.
  final bool isMarked;

  /// The colour of this kind of mark; null means the accent.
  final Color? markColor;

  /// Whether this date is a weekly workday (Tue/Wed/Thu), shaded.
  final bool isWorkday;

  /// Whether this date is read-only (past, or today on the free grid).
  final bool isPast;

  /// Called on tap, or null when the cell is inert.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // A marked day still open is the picked one. A past one keeps its mark as
    // a faded wash: the record is history, not a choice still open. A colour
    // of its own (a sick day) is a wash too.
    final picked = isMarked && markColor == null && !isPast;
    return AppDayCell(
      '$day',
      onTap: onTap,
      selected: picked,
      muted: isPast,
      color: isMarked
          ? markColor ?? colors.primary
          : isWorkday
          ? colors.onSurfaceVariant
          : null,
      below: badge
          ? AppDot(
              key: const ValueKey<String>('day-badge'),
              color: picked ? colors.onPrimary : colors.onSurface,
            )
          : null,
    );
  }
}
