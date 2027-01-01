/// What each verb does with the parts.
library;

import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:wake_alarm_pc/src/cli/parts.dart';
import 'package:wake_alarm_pc/src/cli/wake_runner.dart';
import 'package:wake_alarm_pc/src/day/session_refresh.dart';
import 'package:wake_alarm_pc/src/fallback/evening_ring.dart';
import 'package:wake_alarm_pc/src/pc_wake_mode.dart';
import 'package:wake_alarm_pc/src/phone/morning_facts.dart';
import 'package:wake_alarm_pc/src/phone/phone_events.dart';
import 'package:wake_alarm_pc/src/phone/phone_log.dart';
import 'package:wake_alarm_pc/src/ring/ring_backend.dart';
import 'package:wake_alarm_pc/src/ring/ring_wav.dart';
import 'package:wake_alarm_pc/src/sync/alarm_source.dart';

/// `trigger`
Future<int> triggerJob(WakeParts parts, Words words) async {
  words.rest(0);
  if (words.has('dry-run')) {
    words.say(await parts.trigger.dryRun());
  } else {
    await parts.trigger.tick();
  }
  return 0;
}

/// `session`
Future<int> sessionJob(WakeParts parts, Words words) async {
  words.rest(0);
  final session = parts.session;
  final entry = words.one(const ['refresh', 'show']) == 'refresh'
      ? await session.refresh()
      : session.read();
  if (entry == null) {
    words.say('no verified morning session');
    return 1;
  }
  words
    ..say(pythonJsonEncode(entry, indent: 2))
    ..say(describeSession(entry, parts.home.now()));
  return 0;
}

/// `strip`
Future<int> stripJob(WakeParts parts, Words words) async {
  words.rest(0);
  await parts.strip.show();
  return 0;
}

/// `fallback`
Future<int> fallbackJob(WakeParts parts, Words words) async {
  final (mode, now) = _modeAndTime(parts, words, 'tick');
  final planted = _planted(words, mode);
  switch (mode) {
    case 'show':
      words.say(await parts.morning.show(now));
    case 'dry-run':
      words.say(
        inEvening(now)
            ? await parts.evening.dryRun(now, planted)
            : await parts.morning.dryRun(now, planted),
      );
    case _:
      inEvening(now)
          ? await parts.evening.tick(now)
          : await parts.morning.tick(now);
  }
  return 0;
}

/// `rtc`
Future<int> rtcJob(WakeParts parts, Words words) async {
  final (mode, now) = _modeAndTime(parts, words, 'arm');
  if (mode == 'arm') return await parts.rtc.arm(now) ? 0 : 1;
  words.say(await parts.rtc.describe(now, all: mode == 'show'));
  return 0;
}

/// `audit`
Future<int> auditJob(WakeParts parts, Words words) async {
  final given = words.rest(1).firstOrNull;
  final day = given == null ? parts.home.today() : Day.tryParse(given);
  if (day == null) words.wrong('$given is not a day, as 2027-01-31');
  final audit = parts.audit;
  final onlyPrint = words.has('stdout');
  final file = audit.fileOf(day);
  if (file.existsSync() && !onlyPrint && !words.has('force')) {
    parts.home.warn('${file.path} is there already; use --stdout or --force');
    return 2;
  }
  final (text, flags) = await audit.report(day);
  words.say(text.trimRight());
  return onlyPrint || audit.write(day, text, flags) ? 0 : 1;
}

/// `ring`: what the unit of root runs as the user when PipeWire holds the card.
Future<int> ringJob(WakeParts parts, Words words) async {
  final files = words.rest(2);
  if (files.length != 2) words.wrong('Give the two files RISE and LOOP');
  final log = parts.home.log;
  final ring = PipeWireRing(parts.commands, (
    rise: File(files.first),
    loop: File(files.last),
  ), log);
  void tell(String why, String detail, {required bool started}) => log.event(
    'ring_backend',
    'pipewire for root unit (${started ? 'started' : 'FAILED'})',
    {'backend': ring.name, 'why': why, 'started': started, 'detail': detail},
  );
  var stopping = false;
  final end = parts.ended().then((_) => stopping = true);
  try {
    final (ok, detail) = await ring.start();
    tell('root unit found the card busy', detail, started: ok);
    if (!ok) return 1;
    while (!stopping) {
      if (!await ring.pump()) {
        tell('pw-play stopped mid-ring', 'pump failed', started: false);
        return 1;
      }
      await Future.any([Future<void>.delayed(const Duration(seconds: 1)), end]);
    }
    return 0;
  } finally {
    await ring.stop();
  }
}

/// `ring-wav`
Future<int> ringWavJob(WakeParts parts, Words words) async {
  words.rest(0);
  final (:rise, :loop) = writeRing(Directory(words.needed('write')));
  words
    ..say(rise.path)
    ..say(loop.path);
  return 0;
}

/// `pc-wake-mode`
Future<int> pcWakeModeJob(WakeParts parts, Words words) async {
  words
    ..rest(0)
    ..say(pcWakeMode(parts.home));
  return 0;
}

/// `sync`
Future<int> syncJob(WakeParts parts, Words words) async {
  words.rest(0);
  final life = words.has('no-cache') ? Duration.zero : cacheLife;
  words.say('${await parts.alarms.today(maxAge: life)}');
  return 0;
}

/// `weight`
Future<int> weightJob(WakeParts parts, Words words) =>
    _fact(parts, words, newestWeight);

/// `energy`
Future<int> energyJob(WakeParts parts, Words words) =>
    _fact(parts, words, newestEnergy);

Future<int> _fact(
  WakeParts parts,
  Words words,
  Map<String, Object?>? Function(List<PhoneLog> logs) newest,
) async {
  words.rest(0);
  final published = await parts.phone.fetch(offline: true);
  if (published == null) return 1;
  final fact = newest(phoneLogsOf(published, parts.home.log));
  if (fact == null) return 1;
  words.say(pythonJsonEncode(fact));
  return 0;
}

(String, DateTime) _modeAndTime(WakeParts parts, Words words, String act) {
  words.rest(0);
  final mode = words.one([act, 'dry-run', 'show']);
  final text = words.value('at');
  if (text == null) return (mode, parts.home.now());
  if (mode != 'dry-run') words.wrong('--at only goes with --dry-run');
  return (mode, localInstant(text) ?? words.wrong('--at $text is no time'));
}

List<Published>? _planted(Words words, String mode) {
  final path = words.value('published');
  if (path == null) return null;
  if (mode != 'dry-run') words.wrong('--published only goes with --dry-run');
  try {
    final json = jsonOrNull(File(path).readAsStringSync());
    if (json is! List<Object?>) words.wrong('--published $path: not a list');
    return [
      for (final pair in json)
        if (pair case [final String device, final Object log])
          (device, log is String ? log : pythonJsonEncode(log))
        else
          words.wrong('--published $path: $pair is no [device, log]'),
    ];
  } on FileSystemException catch (error) {
    words.wrong('--published $path: ${error.message}');
  }
}
