/// What the phone writes about its ring, its penalty and itself.
library;

import 'package:python_compat/python_compat.dart';

/// The days in a row without getting up, and how long the phone is locked.
typedef StickState = ({int streak, String? lockedThrough, String? lastMiss});

/// One line of the log that the phone keeps.
class PhoneEvent {
  /// Creates it.
  const new(this.at, this.kind, [this.data = const {}]);

  /// When, as the phone wrote it.
  final String at;

  /// What happened: `bypass`, `dismissed`, `away`, `notifications`, ...
  final String kind;

  /// The rest.
  final Map<String, Object?> data;

  /// When, in local time; null when it cannot be read.
  DateTime? get instant => localInstant(at);

  /// The same event of two devices has the same text here.
  String get identity => pythonJsonEncode([at, kind, data], sortKeys: true);

  /// Reads one entry; null without a time or a kind.
  static PhoneEvent? of(Object? value) => switch (value) {
    {'at': final String at, 'kind': final String kind}
        when at.isNotEmpty && kind.isNotEmpty =>
      PhoneEvent(at, kind, switch (value['data']) {
        final Map<String, Object?> data => data,
        _ => const {},
      }),
    _ => null,
  };
}

/// [text] in local time; a text without a zone is local already.
DateTime? localInstant(Object? text) =>
    text is String ? pythonInstantOf(text)?.toLocal() : null;

/// [value] when it is a text, and an empty one when not. A `null` in the JSON
/// must never become the word "None".
String textOf(Object? value) => value is String ? value : '';

/// Whether [value] is a day as `2027-01-01`.
bool isDay(String value) => value.length == 10 && Day.tryParse(value) != null;

/// The day on which the phone last opened its ring screen.
String? ringDayOf(Object? value, [String device = '']) => switch (value) {
  {'date': final String date} when isDay(date) => date,
  _ => null,
};

/// Reads the penalty of the phone.
StickState? stickStateOf(Object? value, [String device = '']) {
  if (value is! Map<String, Object?>) return null;
  final streak = value['streak'];
  if (streak is! int || streak < 0) return null;
  String? text(String name) => switch (value[name]) {
    final String text when text.isNotEmpty => text,
    _ => null,
  };
  return (
    streak: streak,
    lockedThrough: text('locked_through'),
    lastMiss: text('last_miss'),
  );
}
