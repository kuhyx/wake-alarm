/// Web Audio double beeps.
library;

import 'dart:js_interop';

@JS('AudioContext')
extension type _Context._(JSObject _) implements JSObject {
  external _Context();
  external String get state;
  external double get currentTime;
  external JSObject get destination;
  external JSPromise<JSAny?> resume();
  external _Oscillator createOscillator();
}

extension type _Oscillator._(JSObject _) implements JSObject {
  external _Param get frequency;
  // Web Audio attributes are only written here.
  // ignore: avoid_setters_without_getters
  external set type(String value);
  external void connect(JSObject node);
  external void start(double when);
  external void stop(double when);
}

extension type _Param._(JSObject _) implements JSObject {
  // Only written here.
  // ignore: avoid_setters_without_getters
  external set value(double v);
}

/// The alarm tone.
class Beeper {
  _Context? _context;

  /// Whether the browser already allows sound.
  bool get unlocked => _context?.state == 'running';

  /// Allows sound; a browser only grants it from a tap.
  void unlock() {
    final context = _context ??= _Context();
    if (context.state != 'running') context.resume();
  }

  /// One double beep.
  void beep() {
    final context = _context;
    if (context == null || context.state != 'running') return;
    for (final offset in <double>[0, 0.3]) {
      final at = context.currentTime + offset;
      context.createOscillator()
        ..type = 'square'
        ..frequency.value = 880
        ..connect(context.destination)
        ..start(at)
        ..stop(at + 0.18);
    }
  }
}
