import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:wake_alarm_sync/services/alarm_scheduler.dart';
import 'package:wake_alarm_sync/services/room_proof.dart';

/// Shown on a live leg: a walk stands in for the room's tag.
///
/// The way out that needs no object: no tag, no barcode, no camera, no
/// network, only the phone. It costs what the ring asks when its tags are
/// dead, [RoomProof.requiredStepsNoTags], counted from the tap.
class WalkButton extends StatefulWidget {
  /// Creates the button; give it a key per leg, so each leg is a new walk.
  const WalkButton({
    required this.scheduler,
    required this.onStep,
    required this.onWalked,
    super.key,
  });

  /// Reads the phone's step counter.
  final AlarmScheduler scheduler;

  /// Called at the start and whenever the count has climbed.
  final VoidCallback onStep;

  /// Called once, when the walk is long enough.
  final VoidCallback onWalked;

  @override
  State<WalkButton> createState() => _WalkButtonState();
}

class _WalkButtonState extends State<WalkButton> {
  static const int _needed = RoomProof.requiredStepsNoTags;

  Timer? _timer;
  int _steps = 0;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _start() {
    widget.onStep();
    unawaited(widget.scheduler.beginStepCount());
    setState(
      () => _timer = Timer.periodic(
        const Duration(seconds: 2),
        (_) => unawaited(_poll()),
      ),
    );
  }

  Future<void> _poll() async {
    final steps = await widget.scheduler.stepsSinceRingStart();
    if (!mounted || _timer == null) return;
    if (steps > _steps) widget.onStep();
    if (steps < _needed) {
      setState(() => _steps = steps);
      return;
    }
    _timer?.cancel();
    setState(() => _timer = null);
    widget.onWalked();
  }

  @override
  Widget build(BuildContext context) {
    final walking = _timer != null;
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          FilledButton(
            key: const Key('session-walk'),
            onPressed: walking ? null : _start,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(
                  // Below zero: the phone has no step reading at all.
                  _steps < 0 ? Icons.sensors_off : Icons.directions_walk,
                  semanticLabel: _steps < 0
                      ? 'The step counter does not answer'
                      : 'Walk $_needed steps instead of the tag',
                ),
                const SizedBox(width: 8),
                Text('${_steps < 0 ? 0 : _steps}/$_needed'),
              ],
            ),
          ),
          if (walking) ...<Widget>[
            const SizedBox(height: 12),
            LinearProgressIndicator(value: _steps < 0 ? 0 : _steps / _needed),
          ],
        ],
      ),
    );
  }
}
