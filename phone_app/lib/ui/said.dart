/// Marks a sentence that is only said, never drawn.
library;

/// [spoken] goes to TalkBack (and to the icon that the cue picks from its
/// words). No widget paints it: show an icon, a number or one word instead.
String said({required String spoken}) => spoken;
