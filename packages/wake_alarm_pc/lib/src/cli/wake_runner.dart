/// The verbs of the program and the words that each of them takes.
///
/// The exit codes are those of the Python twin: 2 for a wrong command line.
library;

import 'dart:io';

import 'package:args/args.dart';
import 'package:args/command_runner.dart';
import 'package:wake_alarm_pc/src/cli/jobs.dart';
import 'package:wake_alarm_pc/src/cli/parts.dart';

/// Makes the parts for the component of the log; null is the journal alone.
typedef MakeParts = WakeParts Function(String? component);

/// What a verb does; its exit code.
typedef Job = Future<int> Function(WakeParts parts, Words words);

/// Runs [arguments]; the exit code. The answer goes to [say].
Future<int> runWake(
  List<String> arguments,
  MakeParts make, {
  void Function(String text) say = _say,
  void Function(String text) complain = _complain,
}) async {
  final runner = CommandRunner<int>(
    'wake_alarm',
    'The PC side of wake_alarm. The phone is the alarm; this starts the '
        'morning, rings when the phone is silent, and wakes the PC.',
  );
  for (final (name, help, options, component, job) in _verbs) {
    runner.addCommand(
      _Verb(name, help, (words) {
        final usage = runner.commands[name]!.usageException;
        return job(make(component(words)), Words(words, say, usage));
      }, options),
    );
  }
  try {
    return await runner.run(arguments) ?? 0;
  } on UsageException catch (error) {
    complain('$error');
    return 2;
  }
}

void _say(String text) => stdout.writeln(text);

void _complain(String text) => stderr.writeln(text);

/// The words after the verb.
class Words {
  /// Creates it.
  const new(this._words, this.say, this.wrong);

  final ArgResults _words;

  /// Prints the answer.
  final void Function(String text) say;

  /// Ends the program because of a wrong command line.
  final Never Function(String message) wrong;

  /// Whether the switch [name] is there.
  bool has(String name) => _words.flag(name);

  /// The value of [name].
  String? value(String name) => _words.option(name);

  /// The value of [name], which must be there.
  String needed(String name) => value(name) ?? wrong('Give --$name');

  /// The words that are no options; at most [most] of them.
  List<String> rest(int most) {
    final rest = _words.rest;
    return rest.length > most ? wrong('Unknown words: $rest') : rest;
  }

  /// The one switch of [names] that is there.
  String one(List<String> names) {
    final there = names.where(has).toList();
    return there.length == 1
        ? there.single
        : wrong('Give exactly one of ${names.map((n) => '--$n').join(', ')}');
  }
}

class _Verb extends Command<int> {
  new(
    this.name,
    this.description,
    this._run,
    void Function(ArgParser parser) options,
  ) {
    options(argParser);
  }

  @override
  final String name;

  @override
  final String description;

  final Future<int> Function(ArgResults words) _run;

  @override
  Future<int> run() => _run(argResults!);
}

typedef _Row = (
  String name,
  String help,
  void Function(ArgParser parser) options,
  String? Function(ArgResults words) component,
  Job job,
);

final List<_Row> _verbs = [
  (
    'trigger',
    'Starts the morning routine when the alarm is due.',
    (p) =>
        p.addFlag('dry-run', help: 'Say it, start nothing', negatable: false),
    _named('trigger'),
    triggerJob,
  ),
  (
    'session',
    'The morning of today, signed, for the other lock apps.',
    (p) => p
      ..addFlag('refresh', help: 'Read the phone, write', negatable: false)
      ..addFlag('show', help: 'Print the file', negatable: false),
    _named('session'),
    sessionJob,
  ),
  (
    'strip',
    'Shows the reminder while the morning goes on.',
    _none,
    _named('session-strip'),
    stripJob,
  ),
  (
    'fallback',
    'Rings when the phone did not.',
    (p) => _modes(p, 'tick').addOption(
      'published',
      help: 'With --dry-run: a file with the logs of the phone',
    ),
    _only('fallback', 'tick'),
    fallbackJob,
  ),
  (
    'rtc',
    'Lets the hardware clock wake the PC before the alarm.',
    (p) => _modes(p, 'arm'),
    _only('rtc', 'arm'),
    rtcJob,
  ),
  (
    'audit',
    'Reports on the morning of a day; today if none is given.',
    (p) => p
      ..addFlag(
        'stdout',
        aliases: ['dry-run'],
        help: 'Print it, write nothing',
        negatable: false,
      )
      ..addFlag('force', help: 'Replace the report', negatable: false),
    (words) => words.flag('stdout') ? null : 'audit',
    auditJob,
  ),
  (
    'ring',
    'Plays RISE and then LOOP through PipeWire until it is stopped.',
    _none,
    _named('ring'),
    ringJob,
  ),
  (
    'ring-wav',
    'Makes the two files of the sound.',
    (p) => p.addOption('write', help: 'The folder'),
    _named(null),
    ringWavJob,
  ),
  (
    'pc-wake-mode',
    'Prints how this PC goes down for the night.',
    _none,
    _named(null),
    pcWakeModeJob,
  ),
  (
    'sync',
    'Prints the alarm that the phone published.',
    (p) => p
      ..addFlag('show', help: 'The same as nothing', negatable: false)
      ..addFlag('no-cache', help: 'Ask the phone now', negatable: false),
    _named('sync'),
    syncJob,
  ),
  (
    'weight',
    'Prints the last weight as JSON; exit code 1 without one.',
    _none,
    _named(null),
    weightJob,
  ),
  (
    'energy',
    'Prints the last energy as JSON; exit code 1 without one.',
    _none,
    _named(null),
    energyJob,
  ),
];

void _none(ArgParser parser) {}

String? Function(ArgResults) _named(String? component) =>
    (_) => component;

/// Only the run that acts writes to the file of events.
String? Function(ArgResults) _only(String component, String act) =>
    (words) => words.flag(act) ? component : null;

ArgParser _modes(ArgParser parser, String act) => parser
  ..addFlag(act, help: 'Decide and do it', negatable: false)
  ..addFlag('dry-run', help: 'Decide, change nothing', negatable: false)
  ..addFlag('show', help: 'What is known now', negatable: false)
  ..addOption('at', help: 'With --dry-run: as if it was this local time');
