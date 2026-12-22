import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:crdt_sync/crdt_sync_io.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// The log file [name] in the app's documents directory.
Future<LogPersistence> defaultLogPersistence(String name) async {
  final dir = await getApplicationDocumentsDirectory();
  return FileLogPersistence(File(p.join(dir.path, name)));
}
