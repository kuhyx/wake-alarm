import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wake_alarm_sync/services/session_tag_settings.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('starts empty and unconfigured', () async {
    final s = await SessionTagSettings.load();
    expect(s.isConfigured, isFalse);
    expect(s.tagAt(SessionTagSlot.bathroom), isNull);
    expect(s.slotOf('x'), isNull);
  });

  test('saves per slot, stamped, and finds a tag by id', () async {
    await SessionTagSettings.saveTagAt(SessionTagSlot.wardrobe, 'w1');
    final s = await SessionTagSettings.load();
    expect(s.tagAt(SessionTagSlot.wardrobe), 'w1');
    expect(s.tagAt(SessionTagSlot.desk), isNull);
    expect(s.slotOf('w1'), SessionTagSlot.wardrobe);
    expect(s.isConfigured, isTrue);
    expect(DateTime.tryParse(s.editedAt), isNotNull);
  });

  test('replaceAll keeps the given stamp and pads short lists', () async {
    await SessionTagSettings.replaceAll(<String>['b'], '2026-01-01T00:00:00');
    final s = await SessionTagSettings.load();
    expect(s.tagIds, <String>['b', '', '']);
    expect(s.editedAt, '2026-01-01T00:00:00');
  });

  test('malformed storage reads as unset', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      SessionTagSettings.kTagsKey: '{not a list',
    });
    expect((await SessionTagSettings.load()).isConfigured, isFalse);
    SharedPreferences.setMockInitialValues(<String, Object>{
      SessionTagSettings.kTagsKey: '{"a": 1}',
    });
    expect((await SessionTagSettings.load()).isConfigured, isFalse);
  });

  test('backup codes follow the tags in the same list', () async {
    await SessionTagSettings.saveTagAt(SessionTagSlot.desk, 'd1');
    expect((await SessionTagSettings.load()).hasCodes, isFalse);
    await SessionTagSettings.saveCodeAt(SessionTagSlot.wardrobe, 'code:W');
    final s = await SessionTagSettings.load();
    expect(s.tagIds, <String>['', '', 'd1', '', 'code:W', '']);
    expect(s.hasCodes, isTrue);
    expect(s.codeAt(SessionTagSlot.wardrobe), 'code:W');
    expect(s.codeAt(SessionTagSlot.desk), isNull);
    expect(s.slotOf('code:W'), SessionTagSlot.wardrobe);
    await SessionTagSettings.saveTagAt(SessionTagSlot.desk, 'd2');
    expect((await SessionTagSettings.load()).tagIds[4], 'code:W');
  });

  test('a code proves its room without NFC, a tag does not', () {
    const s = SessionTagSettings(
      tagIds: <String>['b', '', '', '', 'code:W', ''],
    );
    bool proves(SessionTagSlot slot, {required bool nfc}) =>
        s.canProve(slot, nfc: nfc);
    expect(proves(SessionTagSlot.bathroom, nfc: true), isTrue);
    expect(proves(SessionTagSlot.bathroom, nfc: false), isFalse);
    expect(proves(SessionTagSlot.wardrobe, nfc: false), isTrue);
    expect(proves(SessionTagSlot.desk, nfc: true), isFalse);
  });

  test('the PC word names a room, and only a known one', () {
    const s = SessionTagSettings();
    expect(s.slotOf('backup:desk'), SessionTagSlot.desk);
    expect(s.slotOf('backup:cellar'), isNull);
  });
}
