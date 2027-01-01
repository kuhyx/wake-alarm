/// Reminds him that the morning is begun but not done.
///
/// The locks are open then, and come back at a time that nothing else shows.
/// The reminder is a block in the status bar; without a bar, a notification.
library;

import 'dart:io';

import 'package:wake_alarm_pc/src/base/state_file.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';
import 'package:wake_alarm_pc/src/strip/status_bar.dart';
import 'package:wake_alarm_pc/src/strip/strip_text.dart';

const _refresh = [
  '--user', 'start', '--no-block', 'wake-alarm-session.service', //
];

// How many seconds between two looks for a bar, and between two refreshes.
const _barEvery = 5;
const _refreshEvery = 30;

/// Shows the reminder until the morning is over.
class SessionStrip {
  /// Creates it; tests pass a [run] that starts nothing.
  new(
    this.home,
    this.bar, {
    Future<int> Function(String program, List<String> arguments)? run,
    Future<void> Function(Duration)? sleep,
  }) : _run = run ?? _start,
       _sleep = sleep ?? Future<void>.delayed;

  /// The file, the clock and the log.
  final WakeHome home;

  /// The status bar.
  final StatusBar bar;

  final Future<int> Function(String program, List<String> arguments) _run;
  final Future<void> Function(Duration) _sleep;

  bool _refreshing = false;
  String? _problem;

  /// Shows it, and looks at the file each second.
  Future<void> show() async {
    String? shown;
    var hasBar = false;
    try {
      for (var second = 0; ; second++) {
        final (:text, :reason) = stripVerdict(home, _read());
        if (text == null) {
          home.log.info('Nothing to show: $reason');
          return;
        }
        final hadBar = hasBar;
        if (second % _barEvery == 0) hasBar = bar.isRunning;
        if (text != shown || hasBar != hadBar) {
          hasBar ? bar.show(text) : await _notify(text);
          shown = text;
        }
        if (second > 0 && second % _refreshEvery == 0) _askRefresh();
        await _sleep(const Duration(seconds: 1));
      }
    } finally {
      bar.clear();
    }
  }

  /// The file. A problem with it is a warning once, not each second.
  Map<String, Object?>? _read() {
    final file = home.morningSession;
    if (!file.existsSync()) return null;
    final body = StateFile(
      home,
      file,
      what: 'the morning session',
      warn: (message) {
        if (message != _problem) home.warn(message);
        _problem = message;
      },
    ).read();
    if (body.isEmpty) return null;
    _problem = null;
    return body;
  }

  Future<void> _notify(String text) async {
    // The same tag makes the new one take the place of the old one.
    final code = await _run('notify-send', [
      '--hint=string:x-canonical-private-synchronous:wake-alarm-strip',
      'Morning',
      text,
    ]);
    if (code != 0) home.warn('No status bar, and notify-send gave $code');
  }

  void _askRefresh() {
    if (_refreshing) return;
    _refreshing = true;
    _run('systemctl', _refresh)
        .then((code) {
          if (code != 0) home.warn('The start of the refresh gave $code');
        })
        .whenComplete(() => _refreshing = false)
        .ignore();
  }
}

Future<int> _start(String program, List<String> arguments) async {
  try {
    return (await Process.run(program, arguments)).exitCode;
  } on ProcessException {
    return 127;
  }
}
