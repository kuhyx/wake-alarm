/// Runs the Python twin over a home folder of its own.
library;

import 'dart:convert';
import 'dart:io';

/// The repo root.
final Directory repoRoot = () {
  var dir = Directory.current.absolute;
  while (!Directory('${dir.path}/wake_alarm/tests').existsSync()) {
    dir = dir.parent;
  }
  return dir;
}();

/// Runs [code] with `HOME` at [home] and the clock at [now] (unix seconds);
/// returns what it prints, read as JSON.
Object? runPython(String home, String code, {required double now}) {
  final result = Process.runSync(
    '/usr/bin/python3',
    ['-c', '$_clock\n$code'],
    environment: {
      'HOME': home,
      'PYTHONPATH': repoRoot.path,
      'TWIN_PACKAGES': _userPackages,
      'TWIN_NOW': '$now',
      'PYTHONDONTWRITEBYTECODE': '1',
    },
  );
  if (result.exitCode != 0) throw StateError('${result.stderr}');
  final text = (result.stdout as String).trim();
  return text.isEmpty ? null : jsonDecode(text);
}

// The packages sit under the real home, which the twin does not see. Some are
// links that only `addsitedir` follows.
final String _userPackages =
    (Process.runSync('/usr/bin/python3', [
              '-c',
              'import site; print(site.getusersitepackages())',
            ]).stdout
            as String)
        .trim();

const _clock = '''
import datetime as _d, json, os, site
site.addsitedir(os.environ['TWIN_PACKAGES'])
_now = float(os.environ['TWIN_NOW'])
class _Fixed(_d.datetime):
    @classmethod
    def now(cls, tz=None):
        return cls.fromtimestamp(_now, tz)
_d.datetime = _Fixed
import time as _t
_t.time = lambda: _now
''';
