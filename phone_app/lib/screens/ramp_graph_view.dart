import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wake_alarm_sync/screens/ramp_graph_painter.dart';
import 'package:wake_alarm_sync/services/alarm_ramp.dart';
import 'package:wake_alarm_sync/services/ramp_graph_service.dart';
import 'package:wake_alarm_sync/ui/said.dart';
import 'package:wake_alarm_sync/ui/spoken_label.dart';

/// Forecast days shown before "Expand".
const int kShortForecastDays = 30;

/// The chart with its readout, legend, chips and caption.
///
/// Holds only view state: whether the forecast is expanded, whether the
/// dismiss times show (off on every visit, never saved) and the selected
/// day. Mouse hover and click/tap both select; no touch-only gesture, no
/// zoom, no pan, so it works the same with a mouse on desktop.
class RampGraphView extends StatefulWidget {
  /// Creates the view over [graph].
  const RampGraphView({required this.graph, super.key});

  /// The computed series.
  final RampGraph graph;

  @override
  State<RampGraphView> createState() => _RampGraphViewState();
}

class _RampGraphViewState extends State<RampGraphView> {
  bool _expanded = false;
  bool _showDismiss = false;
  int? _selected;

  RampGraph get _g => widget.graph;

  List<RampPoint> get _forecast {
    final all = _g.forecast.points;
    if (!_expanded) return all.take(kShortForecastDays).toList();
    final floor = _g.forecast.floorDate;
    if (floor == null) return all;
    final upTo = all.indexWhere((p) => !p.day.isBefore(floor));
    return upTo < 0 ? all : all.take(upTo + 8).toList();
  }

  void _select(Offset at, Size size, int count) {
    final i = nearestDayIndex(at.dx, size, count);
    if (i != _selected) setState(() => _selected = i);
  }

  String _readout(List<RampPoint> days) {
    final i = _selected;
    if (i == null || i >= days.length) return ' ';
    final p = days[i];
    final key = rampDateKey(p.day);
    final future = i >= _g.history.length ? ' (forecast)' : '';
    final dismissed = _g.dismiss[key];
    final extra = _showDismiss && dismissed != null
        ? ' · dismissed ${formatMinutes(dismissed)}'
        : '';
    return '$key · ${formatMinutes(p.ringMinutes)}$future$extra';
  }

  String get _rateText {
    final f = _g.forecast;
    return f.rateKind == RampRateKind.ideal
        ? 'Ideal'
        : '${(f.hitRate * 100).round()}%';
  }

  String get _caption {
    final f = _g.forecast;
    if (f.stalled) return 'Stalled';
    final floor = f.floorDate;
    if (floor == null) return '> 10 y';
    if (f.daysLeft == 0) return '$rampFloorLabel ✓';
    return '$rampFloorLabel · ${rampDateKey(floor)} · ${f.daysLeft} d';
  }

  String get _summary {
    final f = _g.forecast;
    final now = formatMinutes(_g.currentMinutes);
    final left = f.stalled || f.daysLeft == null
        ? said(spoken: 'no projection')
        : said(spoken: '$rampFloorLabel in ${f.daysLeft} days');
    return said(spoken: 'Ring time now $now; $left; assumed pace $_rateText.');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = RampGraphColors.of(theme);
    final forecast = _forecast;
    final days = [..._g.history, ...forecast];
    final ring = days.map((p) => p.ringMinutes);
    final shown = _showDismiss ? _g.dismiss : const <String, int>{};
    final yRange = yRangeFor(ring, dismiss: shown.values);
    return LayoutBuilder(
      builder: (context, box) {
        final chartHeight = math
            .max(220, math.min(640, box.maxHeight - 230 - AppPage.room.bottom))
            .toDouble();
        return SingleChildScrollView(
          // The end stays clear of the page's buttons in the corner.
          padding: const EdgeInsets.all(16).add(AppPage.room),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _readout(days),
                key: const Key('ramp-readout'),
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              SpokenLabel(
                semanticLabel: _summary,
                child: SizedBox(
                  height: chartHeight,
                  child: LayoutBuilder(
                    builder: (context, chart) {
                      final size = chart.biggest;
                      return MouseRegion(
                        onHover: (e) =>
                            _select(e.localPosition, size, days.length),
                        // one-look: a tap on the chart canvas, not a button.
                        child: GestureDetector(
                          key: const Key('ramp-chart'),
                          behavior: HitTestBehavior.opaque,
                          onTapDown: (e) =>
                              _select(e.localPosition, size, days.length),
                          child: CustomPaint(
                            size: size,
                            painter: RampGraphPainter(
                              history: _g.history,
                              forecast: _g.forecast.stalled
                                  ? const []
                                  : forecast,
                              dismiss: shown,
                              yRange: yRange,
                              colors: colors,
                              selected: _selected,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                key: const Key('ramp-legend'),
                spacing: 12,
                children: [
                  for (final mark in <String>[
                    '● earned',
                    '○ free',
                    '▲ sick',
                    '× missed',
                    '- - forecast',
                    '— $rampFloorLabel floor',
                  ])
                    Text(
                      mark,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.label,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilterChip(
                    key: const Key('ramp-expand'),
                    label: const Text('Expand'),
                    selected: _expanded,
                    onSelected: _g.forecast.stalled
                        ? null
                        : (v) => setState(() {
                            _expanded = v;
                            _selected = null;
                          }),
                  ),
                  FilterChip(
                    key: const Key('ramp-dismiss'),
                    label: const Text('Dismissals'),
                    selected: _showDismiss,
                    onSelected: (v) => setState(() => _showDismiss = v),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(
                    _g.forecast.stalled
                        ? Icons.pause_circle_outline
                        : Icons.flag_outlined,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(_caption, key: const Key('ramp-caption')),
                  ),
                  const SizedBox(width: 16),
                  const Tooltip(
                    message: 'Pace',
                    child: Icon(Icons.speed, size: 20),
                  ),
                  const SizedBox(width: 8),
                  Text(_rateText, key: const Key('ramp-pace')),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
