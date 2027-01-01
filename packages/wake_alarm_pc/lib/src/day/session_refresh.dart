/// Writes the morning of today into the signed file that other apps read.
///
/// screen-locker and leetcode-guard hold their locks while the morning goes
/// on, and never ask Firebase. Their rule: the signature is good, the date is
/// today, and it is not yet `exempt_until`.
library;

import 'package:wake_alarm_pc/src/base/signed_file.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';
import 'package:wake_alarm_pc/src/day/session_rules.dart';
import 'package:wake_alarm_pc/src/day/workday_penalty.dart';
import 'package:wake_alarm_pc/src/phone/away_place.dart';
import 'package:wake_alarm_pc/src/phone/phone_events.dart';
import 'package:wake_alarm_pc/src/phone/phone_log.dart';
import 'package:wake_alarm_pc/src/phone/phone_view.dart';
import 'package:wake_alarm_pc/src/phone/session_record.dart';
import 'package:wake_alarm_pc/src/sync/alarm_source.dart';
import 'package:wake_alarm_pc/src/sync/phone_store.dart';

// The other apps wait up to 180 s for the file, so this stays under it.
const _patience = Duration(seconds: 150);
const _pause = Duration(seconds: 5);

const _label = 'the morning session';

/// Keeps the file up to date.
class SessionRefresh {
  /// Creates it; tests pass a [sleep] that does not wait and its [clock].
  new(
    this.home, {
    required this.phone,
    required this.penalty,
    Future<void> Function(Duration)? sleep,
    Duration Function()? clock,
  }) : _sleep = sleep ?? Future<void>.delayed,
       _clock = clock ?? _running();

  /// The files, the clock and the log.
  final WakeHome home;

  /// Where the phone publishes.
  final PhoneStore phone;

  /// What a miss costs.
  final WorkdayPenalty penalty;

  final Future<void> Function(Duration) _sleep;
  final Duration Function() _clock;

  /// The file, when its signature is good.
  Map<String, Object?>? read() =>
      readSigned(home, home.morningSession, what: _label);

  /// Reads the phone and writes the file; null when the phone cannot be read.
  /// Then the file stays: it is still the last thing known, and has a date.
  Future<Map<String, Object?>?> refresh() async {
    await penalty.cancelForSickDay();
    final published = await _fetch();
    if (published == null) return null;
    final today = '${home.today()}';
    final logs = phoneLogsOf(published, home.log);
    var record = newestSession(logs);
    if (record != null && record.date != today) {
      home.log.info('The newest morning is ${record.date}, not today');
      record = null;
    }
    final view = PhoneView.of(logs);
    final upAwayAt = view.upAwayAt(today);
    final entry = sessionEntry(
      record,
      home.log,
      today: today,
      refreshedAt: home.seconds,
      alarm: (await AlarmSource(phone).today()).clamped,
      upAwayAt: upAwayAt,
      far: isFar(view.events, today),
    );
    if (!writeSigned(home, home.morningSession, entry, what: _label)) {
      return null;
    }
    await penalty.apply(entry, upAway: upAwayAt != null);
    return entry;
  }

  /// A PC that was just switched on has no network for some seconds, so it
  /// asks again. A refused login it does not ask twice: that only locks it.
  Future<List<Published>?> _fetch() async {
    final start = _clock();
    while (true) {
      try {
        final published = await phone.fetch(throwRefused: true);
        if (published != null) return published;
      } on SignInRefused catch (error) {
        home.warn('The morning session is not refreshed, no retry: $error');
        return null;
      }
      if (_clock() - start + _pause > _patience) {
        home.warn(
          'The morning session is not refreshed: the phone could not be read '
          'for ${_patience.inSeconds} s',
        );
        return null;
      }
      await _sleep(_pause);
    }
  }
}

Duration Function() _running() {
  final watch = Stopwatch()..start();
  return () => watch.elapsed;
}

/// One line about [entry] that a person can read.
String describeSession(Map<String, Object?> entry, DateTime now) {
  final text = entry['exempt_until'];
  final until = localInstant(text);
  final workout = entry['workout_exempt_until'];
  final verdict = until == null
      ? 'no exemption'
      : now.isBefore(until)
      ? 'exempt until $text'
      : 'exemption ended $text';
  return '${entry['date']} ${entry['outcome']} — $verdict'
      '${workout is String ? '; workout lock from $workout' : ''}';
}
