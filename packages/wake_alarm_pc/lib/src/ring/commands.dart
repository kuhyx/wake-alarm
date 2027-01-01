/// The one door to other programs, so that a test can never make this PC ring.
library;

import 'dart:async';
import 'dart:io';

/// A program that plays in the background.
abstract class Player {
  /// Its exit code; null while it runs.
  int? get exitCode;

  /// Ends it. To do it twice is no harm.
  Future<void> stop();
}

/// Starts programs.
class Commands {
  /// Creates it.
  const new();

  /// Runs [line] to its end: whether it worked, and what it said.
  Future<(bool, String)> run(List<String> line) async {
    try {
      final process = await Process.start(line.first, line.sublist(1));
      final out = process.stdout.transform(systemEncoding.decoder).join();
      final err = process.stderr.transform(systemEncoding.decoder).join();
      final code = await process.exitCode.timeout(
        const Duration(seconds: 15),
        onTimeout: () {
          process.kill(ProcessSignal.sigkill);
          return -1;
        },
      );
      final said = [(await out).trim(), (await err).trim()];
      return (
        code == 0,
        said.firstWhere((s) => s.isNotEmpty, orElse: () => ''),
      );
    } on ProcessException catch (error) {
      return (false, '$error');
    }
  }

  /// Starts [line] in the background; with [group] it leads a group of its
  /// own, which ends with it. Throws a [ProcessException].
  Future<Player> start(List<String> line, {bool group = false}) async {
    // setsid execs, so the pid stays and is the id of the group too.
    final full = [if (group) 'setsid', ...line];
    final process = await Process.start(full.first, full.sublist(1));
    unawaited(process.stdout.listen(stdout.add).asFuture<void>());
    unawaited(process.stderr.listen(stderr.add).asFuture<void>());
    return _Running(process, group: group);
  }
}

class _Running implements Player {
  new(this._process, {required this.group}) {
    unawaited(_process.exitCode.then((code) => exitCode = code));
  }

  final Process _process;
  final bool group;

  @override
  int? exitCode;

  @override
  Future<void> stop() async {
    if (group) {
      Process.runSync('kill', ['-TERM', '--', '-${_process.pid}']);
      return;
    }
    if (exitCode != null) return;
    _process.kill();
    await _process.exitCode.timeout(
      const Duration(seconds: 5),
      onTimeout: () {
        _process.kill(ProcessSignal.sigkill);
        return -1;
      },
    );
  }
}
