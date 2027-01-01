/// Rings until someone says why to stop. However it ends, it is silent then.
library;

import 'dart:async';

import 'package:wake_alarm_pc/src/base/wake_log.dart';
import 'package:wake_alarm_pc/src/ring/commands.dart';
import 'package:wake_alarm_pc/src/ring/ring_backend.dart';
import 'package:wake_alarm_pc/src/ring/ring_wav.dart';

/// Why a ring ended that systemd stopped.
const String terminated = 'terminated';

/// Why a ring ended that no backend could play.
const String backendFailed = 'backend_failed';

const _pollEvery = Duration(seconds: 20);

/// Picks a backend and keeps it going.
class RingLoop {
  /// Creates it. [ended] is asked when a ring begins: until then a signal
  /// just ends the program.
  new(
    this.commands,
    this.log, {
    required this.uid,
    required this.ended,
    Future<void> Function(Duration)? sleep,
    Duration Function()? clock,
  }) : _sleep = sleep ?? Future<void>.delayed,
       _clock = clock ?? _running();

  /// What starts programs.
  final Commands commands;

  /// Where the events go.
  final WakeLog log;

  /// The user.
  final String uid;

  /// Completes when systemd wants the ring to stop.
  final Future<void> Function() ended;

  final Future<void> Function(Duration) _sleep;
  final Duration Function() _clock;

  /// Plays [sound] until [poll], asked every 20 s, gives a reason; returns it.
  Future<String> ring(RingSound sound, Future<String?> Function() poll) async {
    var stopping = false;
    final end = ended().then<String?>((_) {
      stopping = true;
      return terminated;
    });
    var backend = await _begin(sound);
    if (backend == null) return backendFailed;
    try {
      var next = _clock() + _pollEvery;
      while (!stopping) {
        if (!await backend!.pump()) {
          backend = await _replace(backend);
          if (backend == null) return backendFailed;
        }
        if (_clock() >= next) {
          final reason = await Future.any([poll(), end]);
          if (reason != null) return reason;
          next = _clock() + _pollEvery;
        }
        await Future.any([_sleep(const Duration(seconds: 1)), end]);
      }
      return terminated;
    } finally {
      await backend?.stop();
    }
  }

  Future<RingBackend?> _begin(RingSound sound) async {
    final (graphical, why) = await graphicalSession(commands, uid);
    if (!graphical) return await _alsa(why);
    final first = PipeWireRing(commands, sound, log);
    final (ok, detail) = await first.start();
    if (!ok) return await _alsa('$why; ${first.name} failed: $detail');
    _tell(first.name, first.name, why, detail, started: true);
    return first;
  }

  Future<RingBackend?> _replace(RingBackend broken) async {
    await broken.stop();
    if (broken is AlsaRing) return null;
    return await _alsa(
      '${broken.name} stopped playing mid-ring',
      event: 'alsa after ${broken.name} died',
    );
  }

  Future<RingBackend?> _alsa(String why, {String event = 'alsa'}) async {
    final backend = AlsaRing(commands, log);
    final (ok, detail) = await backend.start();
    _tell(backend.name, event, why, detail, started: ok);
    return ok ? backend : null;
  }

  void _tell(
    String backend,
    String event,
    String why,
    String detail, {
    required bool started,
  }) => log.event(
    'ring_backend',
    '$event (${started ? 'started' : 'FAILED'})',
    {'backend': backend, 'why': why, 'started': started, 'detail': detail},
  );
}

Duration Function() _running() {
  final watch = Stopwatch()..start();
  return () => watch.elapsed;
}
