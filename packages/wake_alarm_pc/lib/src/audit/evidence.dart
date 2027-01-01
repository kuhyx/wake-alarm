/// What the audit knows about one morning.
library;

import 'package:python_compat/python_compat.dart';
import 'package:wake_alarm_pc/src/phone/phone_events.dart';

/// A named event of this PC.
typedef PcEvent = ({DateTime at, String name, Map<String, Object?> fields});

/// That this PC came up: `boot`, or `resume` and from which sleep.
typedef Up = ({DateTime at, String kind});

/// What was expected, and what there was. [ok] is null when it does not apply
/// to this morning.
typedef Check = ({String name, bool? ok, String detail});

/// The facts about [day]. All lists are in the order of time.
class Evidence {
  /// Creates it.
  const new({
    required this.day,
    required this.now,
    required this.alarmAt,
    required this.alarmFrom,
    this.isWorkday = false,
    this.freeDay = false,
    this.sickDay = false,
    this.pc = const [],
    this.seen = const [],
    this.ups = const [],
    this.penaltyOf,
    this.phone = const [],
    this.phoneRang = false,
    this.stick,
    this.lastPush,
  });

  /// The morning.
  final Day day;

  /// When the audit runs.
  final DateTime now;

  /// The alarm of the day.
  final DateTime alarmAt;

  /// How that is known.
  final String alarmFrom;

  /// Whether a miss costs something on this day.
  final bool isWorkday;

  /// Whether it is a free day.
  final bool freeDay;

  /// Whether it is a sick day without the alarm.
  final bool sickDay;

  /// The events of this PC.
  final List<PcEvent> pc;

  /// When this PC logged anything.
  final List<DateTime> seen;

  /// When this PC came up.
  final List<Up> ups;

  /// The day of the penalty that is on disk.
  final Day? penaltyOf;

  /// The events of the phone.
  final List<PhoneEvent> phone;

  /// Whether the ring screen of the phone opened.
  final bool phoneRang;

  /// The penalty of the phone, as it is now.
  final StickState? stick;

  /// When a phone last wrote to Firebase.
  final DateTime? lastPush;

  /// Why no morning is due; null on a workday with an alarm.
  String? get dayOff => !isWorkday || freeDay
      ? 'not a stick day'
      : sickDay
      ? 'sick day'
      : null;

  /// The events [name] of this PC on the day itself.
  List<PcEvent> pcOn(String name) => [
    for (final event in pc)
      if (event.name == name && Day.of(event.at) == day) event,
  ];

  /// The events of the phone on [other], else on the day itself.
  List<PhoneEvent> phoneOn([Day? other]) => [
    for (final event in phone)
      if (event.instant case final at? when Day.of(at) == (other ?? day)) event,
  ];
}
