/// No sound outside the browser.
class Beeper {
  /// Whether the browser already allows sound.
  bool get unlocked => true;

  /// Allows sound; call from a tap.
  void unlock() {}

  /// One double beep.
  void beep() {}
}
