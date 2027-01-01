/// The two logs: a line for the journal, and one JSON object in a file.
///
/// The Python twin writes the same file, so a morning can be read back from it
/// whichever of them ran.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:python_compat/python_compat.dart';

const int _maxBytes = 5 * 1024 * 1024;
const int _oldFiles = 5;

/// Writes each message to the journal and to the file of events.
///
/// It never throws: a log that fails must not be why an alarm does not ring.
class WakeLog {
  /// Writes as [component] (`trigger`, `fallback`, ...) into [folder].
  new(
    String this.component, {
    required Directory folder,
    this.clock = DateTime.now,
    void Function(String line)? journal,
  }) : _journal = journal ?? stderr.writeln,
       _file = File('${folder.path}/events.jsonl'),
       _last = File('${folder.path}/last_event.json');

  /// Writes to the journal alone.
  new stderrOnly(this.clock, {void Function(String line)? journal})
    : component = null,
      _journal = journal ?? stderr.writeln,
      _file = null,
      _last = null;

  /// What the file calls the part that writes.
  final String? component;

  /// The time now.
  final DateTime Function() clock;

  final void Function(String line) _journal;
  final File? _file;
  final File? _last;

  /// A note. With [onceAs], the file keeps it only when the last such note had
  /// another text there: a job that runs each minute says a thing once.
  void info(String message, {String? onceAs}) =>
      _write('INFO', message, onceAs: onceAs);

  /// A warning.
  void warn(String message, {String? onceAs}) =>
      _write('WARNING', message, onceAs: onceAs);

  /// An error.
  void error(String message) => _write('ERROR', message);

  /// A named event, which the audit finds by its name.
  void event(String name, String message, Map<String, Object?> fields) =>
      _write(
        'INFO',
        '$name: $message',
        logger: 'wake_alarm.events',
        more: {'event': name, 'fields': fields},
      );

  void _write(
    String level,
    String message, {
    String logger = 'wake_alarm',
    String? onceAs,
    Map<String, Object?> more = const {},
  }) {
    final now = clock().toLocal();
    final millis = '${now.millisecond}'.padLeft(3, '0');
    _journal('${_day(now)} ${_time(now)},$millis $logger $level $message');
    final file = _file;
    if (file == null) return;
    try {
      file.parent.createSync(recursive: true);
      final repeats = onceAs == null ? 0 : _repeats(level, onceAs);
      if (repeats == null) return;
      final line = pythonJsonEncode({
        'ts': '${_day(now)}T${_time(now)}${_offset(now)}',
        'level': level,
        'logger': logger,
        'msg': message,
        ...more,
        'dedupe_key': ?onceAs,
        if (repeats > 0) 'suppressed_repeats': repeats,
        'component': component,
      }, sortKeys: true);
      _append(file, '$line\n');
    } on FileSystemException {
      // The journal has the message.
    }
  }

  /// How often this was left out before; null when it repeats the last one.
  int? _repeats(String level, String key) {
    final number = level == 'INFO' ? 20 : 30;
    final digest = '${sha256.convert(utf8.encode('$number:$key'))}'.substring(
      0,
      16,
    );
    final (last, count) = _lastOne();
    final again = digest == last;
    _last!.writeAsStringSync(
      pythonJsonEncode({'digest': digest, 'count': again ? count + 1 : 0}),
    );
    return again ? null : count;
  }

  (String, int) _lastOne() {
    try {
      final body = pythonJsonDecodeBytes(_last!.readAsBytesSync());
      if (body case {'digest': final String digest, 'count': final int count}) {
        return (digest, count);
      }
    } on Exception catch (_) {
      // None yet, or broken: then nothing repeats.
    }
    return ('', 0);
  }

  void _append(File file, String line) {
    final bytes = utf8.encode(line);
    final size = file.existsSync() ? file.lengthSync() : 0;
    if (size > 0 && size + bytes.length >= _maxBytes) _rotate(file.path);
    file.writeAsBytesSync(bytes, mode: FileMode.append, flush: true);
  }

  static void _rotate(String path) {
    for (var number = _oldFiles - 1; number > 0; number--) {
      final old = File('$path.$number');
      if (old.existsSync()) old.renameSync('$path.${number + 1}');
    }
    File(path).renameSync('$path.1');
  }
}

String _two(int number) => '$number'.padLeft(2, '0');

String _day(DateTime at) => '${Day.of(at)}';

String _time(DateTime at) =>
    '${_two(at.hour)}:${_two(at.minute)}:${_two(at.second)}';

String _offset(DateTime at) {
  final minutes = at.timeZoneOffset.inMinutes;
  final size = minutes.abs();
  return '${minutes < 0 ? '-' : '+'}${_two(size ~/ 60)}${_two(size % 60)}';
}
