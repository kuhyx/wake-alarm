import 'package:wake_alarm_sync/services/morning_session.dart';
import 'package:wake_alarm_sync/services/session_log.dart';
import 'package:wake_alarm_sync/services/session_rules.dart';
import 'package:wake_alarm_sync/services/session_tag_settings.dart';

/// Turns a tag tap, a scanned backup barcode or a word from the PC into a
/// step of the live session.
///
/// It can also replace a broken tag on the spot, because Settings is out of
/// reach until the session ends (the desk tag tore on 2026-12-29). The
/// button on the screen does this for the desk only: a new tag for an
/// earlier room could be tapped in bed. The PC (`PcTap.kt`) can name any room.
class SessionTagInput {
  /// The registered tags and barcodes to match against.
  SessionTagSettings tags = const SessionTagSettings();

  /// Whether the next unregistered tag becomes the desk tag.
  bool waiting = false;

  /// Applies [id] to [session] and returns what happened, for the screen.
  Future<String> apply(MorningSession session, String id, DateTime now) async {
    final registered = await _register(id);
    final slot = tags.slotOf(id);
    final detail = slot != null
        ? session.onTag(slot, now)
        : registered
        ? 'New tag registered'
        : 'Unknown tag';
    sessionLog('tag=$id slot=$slot: $detail');
    return detail;
  }

  /// Saves the new tag [id] stands for, if it stands for one.
  ///
  /// A tag any slot already holds is no replacement, so it changes nothing.
  /// A real tag's id has no colon; a barcode or a PC word is never a tag.
  Future<bool> _register(String id) async {
    final SessionTagSlot? slot;
    final String tag;
    if (id.split(':') case ['register', final name, final newTag]) {
      slot = SessionTagSlot.values.asNameMap()[name];
      tag = newTag;
    } else {
      slot = waiting && !id.contains(':') ? SessionTagSlot.desk : null;
      tag = id;
    }
    if (slot == null || tag.isEmpty || tags.slotOf(tag) != null) return false;
    if (slot == SessionTagSlot.desk) waiting = false;
    await SessionTagSettings.saveTagAt(slot, tag);
    tags = await SessionTagSettings.load();
    sessionLog('${slot.name} tag replaced by $tag');
    return true;
  }
}
