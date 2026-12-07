import 'dart:developer' as developer;

import 'package:crdt_sync/crdt_sync.dart';

/// A `RemoteStore` that can read and never write.
///
/// The desktop build wraps every backend in this, so "desktop never
/// publishes" is a property of the type rather than of each caller: a write
/// is dropped (and logged), never sent. A desktop with a stale or partial
/// log therefore cannot push a bad record over the phone's.
class ReadOnlyStore implements RemoteStore {
  /// Wraps the store it reads through.
  ReadOnlyStore(this._inner);

  final RemoteStore _inner;

  /// Writes that were refused, for tests and diagnostics.
  int refusedWrites = 0;

  @override
  Future<List<String>> listDirectory(String path) => _inner.listDirectory(path);

  @override
  Future<String?> getFileText(String path) => _inner.getFileText(path);

  @override
  Future<void> putFileText(
    String path,
    String text, {
    required String message,
  }) async => _refuse('put', path);

  @override
  Future<void> deleteFile(String path, {String message = ''}) async =>
      _refuse('delete', path);

  @override
  Future<bool> canAccessRemote() => _inner.canAccessRemote();

  @override
  void close() => _inner.close();

  void _refuse(String op, String path) {
    refusedWrites++;
    developer.log('read-only: dropped $op $path', name: 'WakeAlarmSync');
  }
}

/// Every device's log under `<prefix>/<device>/<filename>`, merged.
///
/// The read half of `syncLog` with no push. A device whose log does not
/// decode (wrong key, newer app) is skipped, as `syncLog` does.
Future<Log> pullMergedLog(
  RemoteStore client, {
  required String prefix,
  required String filename,
}) async {
  var merged = <String, Record>{};
  for (final device in await client.listDirectory(prefix)) {
    final String? text;
    try {
      text = await client.getFileText('$prefix/$device/$filename');
    } on FormatException {
      continue;
    }
    if (text == null) continue;
    try {
      merged = mergeLogs(merged, logFromJson(text));
      // A wrong-shape log throws a TypeError: skip it like bad JSON.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      continue;
    }
  }
  return merged;
}
