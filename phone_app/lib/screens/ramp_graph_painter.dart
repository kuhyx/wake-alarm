import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wake_alarm_sync/services/alarm_ramp.dart';
import 'package:wake_alarm_sync/services/ramp_graph_service.dart';
import 'package:wake_alarm_sync/ui/day_mark_colors.dart';

/// The colours the chart draws with, all shared tokens.
class RampGraphColors {
  /// Creates the set.
  const RampGraphColors({
    required this.line,
    required this.floor,
    required this.grid,
    required this.label,
    required this.earned,
    required this.free,
    required this.sick,
    required this.missed,
    required this.dismiss,
    this.font,
  });

  /// Reads the set off [theme]; no new palette.
  factory RampGraphColors.of(ThemeData theme) {
    final scheme = theme.colorScheme;
    final status =
        theme.extension<AppStatusColors>() ?? const AppStatusColors.standard();
    return RampGraphColors(
      line: scheme.primary,
      floor: scheme.error,
      grid: scheme.outline,
      label: scheme.onSurfaceVariant,
      earned: status.success,
      free: scheme.primary,
      sick: DayMarkColors.sick,
      missed: scheme.error,
      dismiss: scheme.onSurface,
      font: theme.textTheme.bodySmall?.fontFamily,
    );
  }

  /// The theme's font: text painted on a canvas does not inherit it.
  final String? font;

  /// Step line (history) and dashed forecast.
  final Color line;

  /// The ramp floor line (06:00).
  final Color floor;

  /// Gridlines and axes.
  final Color grid;

  /// Axis labels.
  final Color label;

  /// Filled dot: an earned day.
  final Color earned;

  /// Hollow ring: a free day.
  final Color free;

  /// Triangle: a sick day.
  final Color sick;

  /// Cross: a missed day.
  final Color missed;

  /// Dismiss-time dots.
  final Color dismiss;
}

/// Insets of the plot area inside the canvas (room for the axis labels).
const EdgeInsets kPlotInsets = EdgeInsets.fromLTRB(44, 8, 8, 22);

/// Index of the day nearest [dx] among [count] days drawn in [size].
int nearestDayIndex(double dx, Size size, int count) {
  if (count <= 1) return 0;
  final width = size.width - kPlotInsets.horizontal;
  final step = width / (count - 1);
  final i = ((dx - kPlotInsets.left) / step).round();
  return i.clamp(0, count - 1);
}

/// Draws the ring-time step line, the 06:00 floor, the dashed forecast, the
/// day markers and (optionally) the dismiss times.
class RampGraphPainter extends CustomPainter {
  /// Creates the painter.
  RampGraphPainter({
    required this.history,
    required this.forecast,
    required this.dismiss,
    required this.yRange,
    required this.colors,
    this.selected,
  });

  /// Past days, oldest first.
  final List<RampPoint> history;

  /// Visible forecast days, after [history].
  final List<RampPoint> forecast;

  /// Dismiss minutes by date key; empty when hidden.
  final Map<String, int> dismiss;

  /// `(low, high)` of the y-axis, minutes of day.
  final (int, int) yRange;

  /// Theme colours.
  final RampGraphColors colors;

  /// Index of the highlighted day, if any.
  final int? selected;

  int get _count => history.length + forecast.length;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = kPlotInsets.deflateRect(Offset.zero & size);
    if (plot.width <= 0 || plot.height <= 0 || _count == 0) return;
    final (low, high) = yRange;
    final span = math.max(1, high - low);
    final step = _count == 1 ? 0.0 : plot.width / (_count - 1);
    double x(int i) => plot.left + i * step;
    double y(num minutes) => plot.bottom - (minutes - low) / span * plot.height;

    final grid = Paint()
      ..color = colors.grid
      ..strokeWidth = 1;
    canvas
      ..drawLine(plot.bottomLeft, plot.bottomRight, grid)
      ..drawLine(plot.topLeft, plot.bottomLeft, grid);
    for (final m in <int>{low + 2, rampFloorMinutes, high - 2}) {
      _label(canvas, formatMinutes(m), Offset(2, y(m) - 7));
    }
    final floorY = y(rampFloorMinutes);
    canvas.drawLine(
      Offset(plot.left, floorY),
      Offset(plot.right, floorY),
      Paint()
        ..color = colors.floor
        ..strokeWidth = 1.5,
    );

    final line = Paint()
      ..color = colors.line
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final path = Path()..moveTo(x(0), y(history.first.ringMinutes));
    for (var i = 1; i < history.length; i++) {
      path
        ..lineTo(x(i), y(history[i - 1].ringMinutes))
        ..lineTo(x(i), y(history[i].ringMinutes));
    }
    canvas.drawPath(path, line);

    var prev = history.last.ringMinutes;
    for (var j = 0; j < forecast.length; j++) {
      final i = history.length + j;
      final now = forecast[j].ringMinutes;
      _dashed(canvas, Offset(x(i - 1), y(prev)), Offset(x(i), y(prev)), line);
      if (now != prev) {
        _dashed(canvas, Offset(x(i), y(prev)), Offset(x(i), y(now)), line);
      }
      prev = now;
    }

    for (var i = 0; i < history.length; i++) {
      _marker(canvas, history[i].mark, Offset(x(i), y(history[i].ringMinutes)));
      final d = dismiss[rampDateKey(history[i].day)];
      if (d != null) {
        canvas.drawRect(
          Rect.fromCenter(
            center: Offset(x(i), y(math.min(d, high))),
            width: 4,
            height: 4,
          ),
          Paint()..color = colors.dismiss,
        );
      }
    }

    final sel = selected;
    if (sel != null && sel < _count) {
      canvas.drawLine(
        Offset(x(sel), plot.top),
        Offset(x(sel), plot.bottom),
        grid,
      );
    }
    _label(canvas, rampDateKey(history.first.day), plot.bottomLeft);
    final last = forecast.isEmpty ? history.last : forecast.last;
    _label(canvas, rampDateKey(last.day), Offset(plot.right - 64, plot.bottom));
  }

  void _marker(Canvas canvas, RampDayMark mark, Offset at) {
    switch (mark) {
      case RampDayMark.earned:
        canvas.drawCircle(at, 3, Paint()..color = colors.earned);
      case RampDayMark.free:
        canvas.drawCircle(
          at,
          3.5,
          Paint()
            ..color = colors.free
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
      case RampDayMark.sick:
        canvas.drawPath(
          Path()
            ..moveTo(at.dx, at.dy - 4)
            ..lineTo(at.dx + 4, at.dy + 3)
            ..lineTo(at.dx - 4, at.dy + 3)
            ..close(),
          Paint()..color = colors.sick,
        );
      case RampDayMark.missed:
        final p = Paint()
          ..color = colors.missed
          ..strokeWidth = 1.5;
        canvas
          ..drawLine(at.translate(-3, -3), at.translate(3, 3), p)
          ..drawLine(at.translate(-3, 3), at.translate(3, -3), p);
      case RampDayMark.hold:
      case RampDayMark.none:
        break;
    }
  }

  void _dashed(Canvas canvas, Offset a, Offset b, Paint paint) {
    final length = (b - a).distance;
    if (length == 0) return;
    final dir = (b - a) / length;
    for (var t = 0.0; t < length; t += 6) {
      final end = math.min(t + 3, length);
      canvas.drawLine(a + dir * t, a + dir * end, paint);
    }
  }

  void _label(Canvas canvas, String text, Offset at) {
    (TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: colors.label,
          fontSize: 10,
          fontFamily: colors.font,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout()).paint(canvas, at);
  }

  @override
  bool shouldRepaint(RampGraphPainter old) =>
      old.history != history ||
      old.forecast != forecast ||
      old.dismiss != dismiss ||
      old.yRange != yRange ||
      old.selected != selected;
}
