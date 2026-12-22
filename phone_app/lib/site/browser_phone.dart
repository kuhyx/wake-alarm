/// The browser stand-in for the Kotlin side of the alarm channel.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where the phone would send the app.
enum PhoneScreen {
  /// The alarm is ringing: show the ring screen.
  ring,

  /// The ring was dismissed: back to the home screen.
  home,
}

/// Answers the calls the app makes to the phone, and holds what the phone
/// would: the armed time, the re-ring deadline and whether it is ringing.
///
/// NFC tags and footsteps are stand-ins the visitor presses on the page.
class BrowserPhone extends ChangeNotifier {
  /// Creates the phone; [now] is injectable for tests.
  BrowserPhone({
    required this.prefs,
    required this.sendTag,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    ringing = prefs.getBool(_kRinging) ?? false;
    final time = prefs.getString(_kTime)?.split(':');
    if (time != null) _arm(int.parse(time[0]), int.parse(time[1]));
    final reRing = prefs.getInt(_kReRing);
    if (reRing != null) {
      _reRingAt = DateTime.fromMillisecondsSinceEpoch(reRing);
    }
  }

  static const String _kRinging = 'site.ringing';
  static const String _kTime = 'site.armed';
  static const String _kReRing = 'site.reRingAt';
  static const String _kEvents = 'site.events';
  static const String _kSick = 'site.sickDays';

  /// The phone's storage.
  final SharedPreferences prefs;

  /// Delivers a tag tap to the app, as the phone's NFC reader would.
  final void Function(String tagId) sendTag;

  final DateTime Function() _now;

  /// Called when the app should change screen.
  void Function(PhoneScreen screen)? onScreen;

  /// Whether the alarm sounds now.
  bool ringing = false;

  /// Whether the app is waiting for a tag.
  bool listening = false;

  /// Stand-in footsteps since the ring started.
  int steps = 0;

  /// The next moment the armed alarm fires while this tab is open.
  DateTime? nextRing;

  DateTime? _reRingAt;

  void _arm(int hour, int minute) {
    final now = _now();
    var at = DateTime(now.year, now.month, now.day, hour, minute);
    if (!at.isAfter(now)) {
      at = DateTime(now.year, now.month, now.day + 1, hour, minute);
    }
    nextRing = at;
  }

  /// Rings when the armed time or a re-ring deadline has arrived.
  void tick() {
    final now = _now();
    final next = nextRing;
    final again = _reRingAt;
    if (again != null && !now.isBefore(again)) {
      _reRingAt = null;
      unawaited(prefs.remove(_kReRing));
      ring();
    } else if (next != null && !now.isBefore(next)) {
      _arm(next.hour, next.minute);
      ring();
    }
  }

  /// Starts the alarm and asks for the ring screen.
  void ring() {
    if (ringing) return;
    ringing = true;
    steps = 0;
    unawaited(prefs.setBool(_kRinging, true));
    notifyListeners();
    onScreen?.call(PhoneScreen.ring);
  }

  void _stop() {
    ringing = false;
    unawaited(prefs.setBool(_kRinging, false));
    notifyListeners();
  }

  /// Takes stand-in steps.
  void walk(int count) {
    steps += count;
    notifyListeners();
  }

  /// Handles one call of the app's channel.
  Future<Object?> handle(MethodCall call) async {
    final args = call.arguments;
    switch (call.method) {
      case 'armSchedule' || 'schedule':
        final map = args as Map<Object?, Object?>;
        final hour = map['hour']! as int;
        final minute = map['minute']! as int;
        _arm(hour, minute);
        await prefs.setString(_kTime, '$hour:$minute');
        notifyListeners();
      case 'rearm':
        return nextRing != null;
      case 'hasNfc' || 'startTagRegistration':
        if (call.method == 'startTagRegistration') _listen(true);
        return true;
      case 'stopTagRegistration':
        _listen(false);
      case 'beginStepCount':
        steps = 0;
      case 'stepCount':
        return steps;
      case 'dismiss':
        _stop();
      case 'ringNow':
        ring();
      case 'isRinging':
        return ringing;
      case 'armReRing':
        final millis = (args as Map<Object?, Object?>)['atMillis'] as int?;
        if (millis == null) {
          _reRingAt = null;
          await prefs.remove(_kReRing);
        } else {
          _reRingAt = DateTime.fromMillisecondsSinceEpoch(millis);
          await prefs.setInt(_kReRing, millis);
        }
      case 'finishSession':
        _reRingAt = null;
        await prefs.remove(_kReRing);
      case 'closeRingScreen':
        onScreen?.call(PhoneScreen.home);
      case 'appendEvent':
        final map = args as Map<Object?, Object?>;
        final events = jsonDecode(prefs.getString(_kEvents) ?? '[]') as List
          ..add(<String, Object?>{
            'kind': map['kind'],
            'at': _now().toIso8601String(),
            'data': map['data'],
          });
        await prefs.setString(_kEvents, jsonEncode(events));
      case 'readEvents':
        return prefs.getString(_kEvents) ?? '[]';
      case 'setSickDays':
        final dates = (args as Map<Object?, Object?>)['dates']! as List;
        await prefs.setStringList(_kSick, dates.cast<String>());
      case 'getSickDays':
        return prefs.getStringList(_kSick);
      case 'canUseFullScreenIntent':
        return true;
      case 'morningLive' || 'escapeToday':
        return false;
    }
    return null;
  }

  void _listen(bool value) {
    if (listening == value) return;
    listening = value;
    notifyListeners();
  }

  /// The app attached or dropped its tag handler.
  void setTagHandler({required bool attached}) => _listen(attached);
}
