import 'package:wake_alarm_sync/services/alarm_scheduler.dart';
import 'package:wake_alarm_sync/services/room_proof_settings.dart';
import 'package:wake_alarm_sync/ui/said.dart';

/// Which mechanism satisfied a stage of the separate-room requirement.
enum RoomProofKind {
  /// Tapped the registered NFC tag for the stage that was live.
  nfc,

  /// Walked far enough since the alarm started.
  steps,
}

/// Result of a room-proof attempt.
class RoomProofResult {
  /// Creates a result; [kind] is null when nothing has satisfied yet.
  const RoomProofResult({
    required this.satisfied,
    this.kind,
    this.detail = '',
    this.steps = 0,
  });

  /// Whether this particular check passed.
  final bool satisfied;

  /// Which mechanism satisfied it, or null if none did.
  final RoomProofKind? kind;

  /// Human-readable reason, shown on the ring screen.
  final String detail;

  /// Steps counted so far; 0 for a tag check or an unreadable sensor.
  final int steps;
}

/// The individual checks behind the dismiss sequence.
///
/// **Every check is required, in order** — see `DismissGate`, which owns the
/// sequencing. This class only answers "did this one thing pass right now".
///
/// Nothing here waits on a clock. Until 2026-12-24 a walk without tags also
/// had to outlast two minutes of ringing; it stopped nobody from shaking the
/// phone and then lying there, and left an honest walker with nothing to do.
class RoomProof {
  /// Creates a room-proof checker over [scheduler]'s platform channel.
  RoomProof({
    required this.scheduler,
    this.settings = const RoomProofSettings(),
  });

  /// Platform bridge used to read the step counter.
  final AlarmScheduler scheduler;

  /// The registered tags, one per sequence stage.
  final RoomProofSettings settings;

  /// Steps required between the tags, counted since the alarm started.
  static const int requiredSteps = 25;

  /// Steps required when the tags are skipped, about a minute of walking.
  ///
  /// More than [requiredSteps] because the count is then the only proof of
  /// the walk, with no tag at either end of it.
  static const int requiredStepsNoTags = 100;

  /// The walk's length, depending on whether the tag stages are skipped.
  static int stepsRequired({required bool tagsSkipped}) =>
      tagsSkipped ? requiredStepsNoTags : requiredSteps;

  /// Whether [tagId] is the tag registered for [slot].
  ///
  /// A tag registered for a *different* slot fails here: tapping tag 2 while
  /// stage 1 is live must not advance anything, or the two locations collapse
  /// into one.
  RoomProofResult checkNfc(String tagId, {required int slot}) {
    final expected = settings.tagAt(slot);
    if (expected == null) {
      return RoomProofResult(
        satisfied: false,
        detail: said(spoken: 'No tag ${slot + 1} registered in Settings'),
      );
    }
    if (tagId != expected) {
      return RoomProofResult(
        satisfied: false,
        detail: said(spoken: 'Not tag ${slot + 1}'),
      );
    }
    return RoomProofResult(
      satisfied: true,
      kind: RoomProofKind.nfc,
      detail: said(spoken: 'Tag ${slot + 1} matched'),
    );
  }

  /// Whether enough steps were walked since the ring started.
  Future<RoomProofResult> checkSteps({bool tagsSkipped = false}) async {
    final required = stepsRequired(tagsSkipped: tagsSkipped);
    final steps = await scheduler.stepsSinceRingStart();
    if (steps < 0) {
      return RoomProofResult(
        satisfied: false,
        detail: said(spoken: 'Step sensor unavailable'),
      );
    }
    if (steps < required) {
      return RoomProofResult(
        satisfied: false,
        detail: '$steps/$required steps',
        steps: steps,
      );
    }
    return RoomProofResult(
      satisfied: true,
      kind: RoomProofKind.steps,
      detail: said(spoken: 'Walked far enough'),
      steps: steps,
    );
  }
}
