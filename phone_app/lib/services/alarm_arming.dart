import 'package:wake_alarm_sync/services/alarm_scheduler.dart';

/// Arms the phone's own alarm for a chosen time (item 1: no user interaction).
///
/// Split out of `home_screen.dart` to keep that file under the 250-line gate,
/// and because "what it takes to arm an alarm" is its own concern from "the
/// picker UI".
class AlarmArming {
  /// Creates an armer over [scheduler].
  const AlarmArming(this.scheduler);

  /// Platform bridge to the Kotlin scheduler.
  final AlarmScheduler scheduler;

  /// Arms the alarm for [hour]:[minute].
  ///
  /// Returns an error string when it could not be armed, or null on success.
  /// A revoked full-screen-intent grant is a hard failure, not a warning:
  /// without it the alarm posts a notification the sleeping user never sees,
  /// so reporting success would be a lie the user only discovers at 06:00.
  Future<String?> arm(int hour, int minute) async {
    if (!await scheduler.canUseFullScreenIntent()) {
      return 'Allow notifications and "full screen notifications" for this '
          'app in Android settings — without them the alarm cannot show '
          'over the lockscreen.';
    }
    await scheduler.schedule(hour, minute);
    return null;
  }
}
