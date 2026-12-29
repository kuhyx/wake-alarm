import 'package:wake_alarm_sync/services/session_log.dart';
import 'package:wake_alarm_sync/services/session_tag_settings.dart';

/// Swaps a broken desk tag for a new one while the session is live.
///
/// The desk tag tore on 2026-12-29, and Settings is out of reach until the
/// session ends. Desk only: every earlier leg already proves you are up.
class DeskTagSwap {
  /// Whether the next unregistered tag becomes the desk tag.
  bool waiting = false;

  /// Returns the tags to match [tagId] against, swapped if one was awaited.
  ///
  /// A tag any slot already holds is no replacement, so it changes nothing.
  Future<SessionTagSettings> apply(
    SessionTagSettings tags,
    String tagId,
  ) async {
    if (!waiting || tags.slotOf(tagId) != null) return tags;
    waiting = false;
    await SessionTagSettings.saveTagAt(SessionTagSlot.desk, tagId);
    sessionLog('desk tag replaced by $tagId');
    return await SessionTagSettings.load();
  }
}
