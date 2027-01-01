/// Two ways to make noise: PipeWire, when he is logged in on the screen, and
/// else (the night lockdown, with nobody logged in) a unit of root that plays
/// straight to the sound cards.
library;

import 'dart:io';

import 'package:wake_alarm_pc/src/base/wake_log.dart';
import 'package:wake_alarm_pc/src/ring/commands.dart';
import 'package:wake_alarm_pc/src/ring/ring_wav.dart';

const _unit = 'wake-alarm-ring-alsa.service';
const _monitors = '/usr/local/lib/wake-alarm/ring_alsa.sh';

/// One way to make noise.
abstract class RingBackend {
  /// Its name in the log.
  String get name;

  /// Begins; whether it did, and more about it.
  Future<(bool, String)> start();

  /// Keeps the sound going; false when it broke.
  Future<bool> pump();

  /// Ends it. To do it twice is no harm.
  Future<void> stop();
}

/// Whether the screen shows a session of user [uid], and why.
Future<(bool, String)> graphicalSession(Commands commands, String uid) async {
  final (found, seat) = await commands.run([
    'loginctl', 'show-seat', 'seat0', '-p', 'ActiveSession', //
  ]);
  final session = found ? _values(seat)['ActiveSession'] ?? '' : '';
  if (session.isEmpty) {
    return (false, 'no active session on seat0 (${seat.isEmpty ? '-' : seat})');
  }
  final (known, text) = await commands.run([
    'loginctl', 'show-session', session, //
    '-p', 'Type', '-p', 'Active', '-p', 'User',
  ]);
  final values = known ? _values(text) : const <String, String>{};
  final type = values['Type'];
  if ((type != 'x11' && type != 'wayland') || values['Active'] != 'yes') {
    return (false, 'seat0 session $session is not an active graphical one');
  }
  if (values['User'] != uid) {
    return (false, 'seat0 session $session belongs to ${values['User']}');
  }
  return (true, 'active $type session $session on seat0');
}

Map<String, String> _values(String text) => {
  for (final line in text.split('\n'))
    if (line.indexOf('=') case final at when at >= 0)
      line.substring(0, at): line.substring(at + 1).trim(),
};

/// Plays through PipeWire, as loud as it goes, and on the monitors too.
class PipeWireRing implements RingBackend {
  /// Creates it.
  new(this.commands, this.sound, this.log);

  /// What starts programs.
  final Commands commands;

  /// The files.
  final RingSound sound;

  /// Where a failure goes.
  final WakeLog log;

  Player? _play;
  Player? _screens;

  @override
  String get name => 'pipewire';

  Future<Player> _playing(File file) =>
      commands.start(['pw-play', '--volume', '1.0', file.path]);

  @override
  Future<(bool, String)> start() async {
    for (final line in [
      ['wpctl', 'set-mute', '@DEFAULT_AUDIO_SINK@', '0'],
      ['wpctl', 'set-volume', '@DEFAULT_AUDIO_SINK@', '1.0'],
    ]) {
      final (ok, said) = await commands.run(line);
      if (!ok) return (false, '${line.join(' ')} failed: $said');
    }
    try {
      _play = await _playing(sound.rise);
    } on ProcessException catch (error) {
      return (false, 'pw-play failed: $error');
    }
    try {
      // At night the speakers are off at the knob; the monitors are not.
      _screens = await commands.start([
        _monitors, '--monitors', sound.rise.path, sound.loop.path, //
      ], group: true);
    } on ProcessException catch (error) {
      log.warn('The monitors do not ring: $error');
    }
    return (true, 'pw-play started');
  }

  @override
  Future<bool> pump() async {
    final play = _play;
    if (play == null) return false;
    final code = play.exitCode;
    if (code == null) return true;
    if (code != 0) {
      log.warn('pw-play exited with $code');
      return false;
    }
    try {
      _play = await _playing(sound.loop);
      return true;
    } on ProcessException {
      return false;
    }
  }

  @override
  Future<void> stop() async {
    final players = [_screens, _play];
    _screens = _play = null;
    for (final player in players.nonNulls) {
      await player.stop();
    }
  }
}

/// The unit of root. It loops alone and has a time limit of its own.
class AlsaRing implements RingBackend {
  /// Creates it.
  new(this.commands, this.log);

  /// What starts programs.
  final Commands commands;

  /// Where a failure goes.
  final WakeLog log;

  bool _started = false;

  @override
  String get name => 'alsa';

  @override
  Future<(bool, String)> start() async {
    final (ok, said) = await commands.run([
      'sudo', '-n', 'systemctl', 'start', _unit, //
    ]);
    _started = ok;
    return (ok, ok ? 'unit started' : 'sudo systemctl start failed: $said');
  }

  @override
  Future<bool> pump() async => _started;

  @override
  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    final (ok, said) = await commands.run([
      'sudo', '-n', 'systemctl', 'stop', _unit, //
    ]);
    if (!ok) log.warn('$_unit was NOT stopped: $said');
  }
}
