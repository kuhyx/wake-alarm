/// The fill of a marked day on the two day-pool calendars.
///
/// Free days take the theme's primary. Sick days take `cat-2` from the shared
/// categorical ramp: hue-separated from accent, success, warning and danger,
/// so a sick day is never read as a free day, a warning or an error.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Colours that are calendar content, the same in light and dark.
abstract final class DayMarkColors {
  /// A sick day's fill.
  // one-look: calendar content colour; the library has no categorical ramp.
  static const sick = Color(0xFF398FC0);

  /// Text on [sick]: ink (4.7:1), never light text (3.0:1).
  static const Color onSick = AppPalette.onFill;
}
