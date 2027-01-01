import 'dart:convert';
import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:test/test.dart';
import 'package:wake_alarm_pc/src/phone/phone_log.dart';
import 'package:wake_alarm_pc/src/sync/alarm_source.dart';
import 'package:wake_alarm_pc/src/sync/phone_store.dart';

import 'fakes.dart';

const _cheap = Argon2Params(memoryKiB: 8, iterations: 1, parallelism: 1);

class _Memory implements RemoteStore {
  final Map<String, String> files = {};
  bool down = false;
  int closed = 0;

  Map<String, String> get _all =>
      down ? throw RemoteSyncError('store is down') : files;

  @override
  Future<List<String>> listDirectory(String path) async => {
    for (final key in _all.keys)
      if (key.startsWith('$path/'))
        key.substring(path.length + 1).split('/').first,
  }.toList();

  @override
  Future<String?> getFileText(String path) async => _all[path];

  @override
  Future<void> putFileText(
    String path,
    String text, {
    required String message,
  }) async => _all[path] = text;

  @override
  Future<void> deleteFile(String path, {String message = ''}) async =>
      _all.remove(path);

  @override
  Future<bool> canAccessRemote() async => !down;

  @override
  void close() => closed++;
}

/// The logs without the order of their fields.
List<(String, Object?)>? _read(List<Published>? logs) => logs == null
    ? null
    : [
        for (final (device, body) in logs)
          (device, '${_sorted(jsonDecode(body))}'),
      ];

Object? _sorted(Object? value) => value is Map<String, Object?>
    ? {for (final key in value.keys.toList()..sort()) key: _sorted(value[key])}
    : value;

void main() {
  late FakePc pc;
  late _Memory firebase;
  late _Memory mirror;
  Exception? refusal;

  PhoneStore store() => PhoneStore(
    pc.home,
    firebase: () async => refusal == null ? firebase : throw refusal!,
    mirror: (token) => mirror,
    params: _cheap,
  );

  // What the phone does: it seals its log with the shared password.
  Future<void> publish(_Memory to, List<Published> logs) async {
    final state = await openEncryptedStore(
      store: to,
      oldPrefix: oldPrefix,
      readPassphrase: () async => 'the password',
      params: _cheap,
    );
    for (final (device, text) in logs) {
      await (state as E2eReady).store.putFileText(
        '${E2eLayout.of(oldPrefix).prefix}/$device/alarm.json',
        text,
        message: '',
      );
    }
  }

  void write(File file, String text) => file
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  setUp(() {
    pc = FakePc(DateTime(2026, 12, 17, 7));
    addTearDown(pc.remove);
    firebase = _Memory();
    mirror = _Memory();
    refusal = null;
    write(pc.home.firebaseConfig, '{}');
    write(pc.home.syncPassword, 'the password\n');
  });

  Future<String> alarm({Duration maxAge = Duration.zero}) async =>
      '${await AlarmSource(store()).today(maxAge: maxAge)}';

  test('reads the sealed logs of the phone', () async {
    final logs = phoneWith(pc.now);
    await publish(firebase, logs);
    expect(firebase.files.values.join(), isNot(contains('alarm_hour')));
    expect(_read(await store().fetch()), _read(logs));
    expect(firebase.closed, 1);
  });

  test('a wrong or a missing password reads nothing', () async {
    await publish(firebase, phoneWith(pc.now));
    write(pc.home.syncPassword, 'another one');
    expect(await store().fetch(), isNull);
    pc.home.syncPassword.deleteSync();
    expect(await store().fetch(), isNull);
    expect(await alarm(), '08:00 (fallback)');
  });

  test('without the network the last logs count, where asked', () async {
    final logs = phoneWith(pc.now);
    await publish(firebase, logs);
    await store().fetch();
    firebase.down = true;
    expect(await store().fetch(), isNull);
    expect(_read(await store().fetch(offline: true)), _read(logs));
  });

  test('a refused login is told apart, and not tried again', () async {
    refusal = FirebaseAuthError('sign in: HTTP 400');
    expect(await store().fetch(), isNull);
    expect(store().fetch(throwRefused: true), throwsA(isA<SignInRefused>()));
    refusal = FirebaseAuthError('sign in: HTTP 503');
    expect(await store().fetch(throwRefused: true), isNull);
  });

  group('the alarm comes from', () {
    test('Firebase, and then from the cache for 5 minutes', () async {
      await publish(firebase, phoneWith(pc.now, alarm: (7, 16)));
      expect(await alarm(maxAge: cacheLife), '07:16 (remote)');
      firebase.down = true;
      pc.now = pc.now.add(const Duration(minutes: 4));
      expect(await alarm(maxAge: cacheLife), '07:16 (cache)');
      pc.now = pc.now.add(const Duration(minutes: 2));
      expect(await alarm(maxAge: cacheLife), '07:16 (stale-cache)');
    });

    test('the mirror when Firebase is down', () async {
      await publish(mirror, phoneWith(pc.now, alarm: (7, 10)));
      firebase.down = true;
      expect(await alarm(), '08:00 (fallback)');
      write(pc.home.sharedToken, 'a token');
      expect(await alarm(), '07:10 (remote)');
    });

    test('nowhere on a mirror without a header; we make none', () async {
      firebase.down = true;
      write(pc.home.syncConfig, '{"token": "ours"}');
      expect(await alarm(), '08:00 (fallback)');
      expect(mirror.files, isEmpty);
    });

    test('08:00 once the phone said nothing for 14 days', () async {
      await publish(firebase, phoneWith(pc.now, alarm: (7, 16)));
      expect(await alarm(), '07:16 (remote)');
      pc.now = pc.now.add(const Duration(days: 15));
      expect(await alarm(), '08:00 (fallback)');
    });
  });
}
