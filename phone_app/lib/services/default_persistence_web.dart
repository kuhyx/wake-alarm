import 'package:crdt_sync/crdt_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The log [name] in the browser's own storage.
Future<LogPersistence> defaultLogPersistence(String name) async =>
    _PrefsLogPersistence('log.$name');

class _PrefsLogPersistence implements LogPersistence {
  _PrefsLogPersistence(this._key);

  final String _key;

  @override
  Future<String?> read() async =>
      (await SharedPreferences.getInstance()).getString(_key);

  @override
  Future<void> write(String text) async {
    await (await SharedPreferences.getInstance()).setString(_key, text);
  }
}
