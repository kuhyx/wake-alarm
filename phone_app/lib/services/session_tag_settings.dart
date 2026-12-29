import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// The rooms the morning session walks through, one NFC tag each.
enum SessionTagSlot {
  /// By the scale and the shower; tapped twice, before and after.
  bathroom,

  /// Where the clothes are.
  wardrobe,

  /// Where the day starts — the PC.
  desk,
}

/// Persisted morning-session configuration: one tag per [SessionTagSlot],
/// and one backup barcode for the day that tag is dead.
///
/// Separate from `RoomProofSettings`: those two tags gate the *ring*, these
/// three gate what comes after it. A slot may hold the same physical tag as
/// a ring slot (the bathroom tag is often ring tag 2), but the three session
/// slots must be distinct from each other — one tag satisfying two rooms
/// removes the walk between them.
///
/// A slot left empty is not an error: the session skips that leg. That is
/// what makes the feature usable on the first morning after the update,
/// before any of the three has been registered.
class SessionTagSettings {
  /// Creates settings from the registered tag ids, one per slot.
  const SessionTagSettings({
    this.tagIds = const <String>['', '', ''],
    this.editedAt = '',
  });

  /// SharedPreferences key holding the tag ids as a JSON list.
  static const String kTagsKey = 'session.tagIds';

  /// SharedPreferences key holding when the tags were last changed (ISO).
  ///
  /// The stamp the cross-device merge compares (`session_sync.dart`).
  static const String kEditedAtKey = 'session.editedAt';

  /// What a scanned barcode's id starts with; a tag's id is bare hex.
  static const String codePrefix = 'code:';

  /// Registered tag ids by [SessionTagSlot.index]; '' means unset.
  ///
  /// Once a backup barcode exists, the barcodes follow in the same order.
  /// One list, so they reach a reinstall with the tags (`session_sync.dart`).
  final List<String> tagIds;

  /// When [tagIds] was last set, ISO format, or '' when never.
  final String editedAt;

  /// The tag registered for [slot], or null when unset.
  String? tagAt(SessionTagSlot slot) => _at(slot.index);

  /// The backup barcode for [slot] with its [codePrefix], or null when unset.
  String? codeAt(SessionTagSlot slot) => _at(_codeIndex(slot));

  /// Whether any slot has a backup barcode.
  bool get hasCodes => SessionTagSlot.values.any((s) => codeAt(s) != null);

  /// Whether [slot] can be proven at all, with [nfc] saying if tags read.
  bool canProve(SessionTagSlot slot, {required bool nfc}) =>
      (nfc && tagAt(slot) != null) || codeAt(slot) != null;

  static int _codeIndex(SessionTagSlot slot) =>
      SessionTagSlot.values.length + slot.index;

  String? _at(int index) {
    final id = index < tagIds.length ? tagIds[index] : '';
    return id.isEmpty ? null : id;
  }

  /// Which slot [tagId] is registered under, or null for an unknown tag.
  SessionTagSlot? slotOf(String tagId) {
    for (final slot in SessionTagSlot.values) {
      if (tagAt(slot) == tagId || codeAt(slot) == tagId) return slot;
      // The PC (`PcTap.kt`) or a walk (`WalkButton`) stands in for a tag.
      if (tagId == 'backup:${slot.name}') return slot;
    }
    return null;
  }

  /// Whether any slot is registered at all.
  bool get isConfigured => tagIds.any((id) => id.isNotEmpty);

  /// Normalises [raw] to one entry per slot, or two with backup barcodes.
  static List<String> padded(List<String> raw) {
    final slots = SessionTagSlot.values.length;
    return List<String>.generate(
      raw.length > slots ? 2 * slots : slots,
      (i) => i < raw.length ? raw[i] : '',
    );
  }

  /// Loads the stored configuration.
  static Future<SessionTagSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(kTagsKey);
    if (stored == null) return const SessionTagSettings();
    return SessionTagSettings(
      tagIds: padded(_decode(stored)),
      editedAt: prefs.getString(kEditedAtKey) ?? '',
    );
  }

  /// Decodes the stored JSON list, treating anything malformed as unset.
  static List<String> _decode(String stored) {
    try {
      final decoded = jsonDecode(stored);
      if (decoded is! List) return const <String>[];
      return decoded.whereType<String>().toList();
    } on FormatException {
      return const <String>[];
    }
  }

  /// Stores [tagId] in [slot], leaving the others untouched, stamped now.
  static Future<void> saveTagAt(SessionTagSlot slot, String tagId) async =>
      await _saveAt(slot.index, (await load()).tagIds, tagId);

  /// Stores [code] (with its [codePrefix]) as [slot]'s backup, stamped now.
  static Future<void> saveCodeAt(SessionTagSlot slot, String code) async =>
      await _saveAt(_codeIndex(slot), (await load()).tagIds, code);

  static Future<void> _saveAt(int index, List<String> ids, String id) async {
    final next = <String>[...ids];
    while (next.length <= index) {
      next.add('');
    }
    next[index] = id;
    await replaceAll(next, DateTime.now().toIso8601String());
  }

  /// Stores [tagIds] wholesale with the given [editedAt].
  ///
  /// The sync merge uses this to apply a winner from another install with
  /// that side's real edit time, so the next merge does not push it back.
  static Future<void> replaceAll(List<String> tagIds, String editedAt) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kTagsKey, jsonEncode(padded(tagIds)));
    await prefs.setString(kEditedAtKey, editedAt);
  }
}
