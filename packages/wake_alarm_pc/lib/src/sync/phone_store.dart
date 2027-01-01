/// Reads what the phone published: from Firebase, else from the GitHub mirror.
///
/// Both hold the same sealed files under the shared sync password. Without it,
/// or with a wrong one, nothing was published, and the alarm comes from the
/// cache or is 08:00.
library;

import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:crdt_sync/crdt_sync_io.dart';
import 'package:wake_alarm_pc/src/base/wake_home.dart';
import 'package:wake_alarm_pc/src/phone/alarm_time.dart';
import 'package:wake_alarm_pc/src/phone/phone_log.dart';
import 'package:wake_alarm_pc/src/sync/logs_cache.dart';

/// The folder of the phones before the files were sealed.
const String oldPrefix = 'wake-alarm-sync/devices';

const _app = 'wake_alarm';
const _fileName = 'alarm.json';

// A slow read must not hold up a job of each minute.
const _timeout = Duration(seconds: 10);

/// Firebase refused the login itself: to ask again gives the same answer.
class SignInRefused implements Exception {
  /// Creates it.
  const new(this.reason);

  /// What Firebase said.
  final String reason;

  @override
  String toString() => reason;
}

/// Opens Firebase.
typedef OpenFirebase = Future<RemoteStore> Function();

/// Opens the mirror with a token.
typedef OpenMirror = RemoteStore Function(String token);

/// Reads the two stores.
class PhoneStore {
  /// Creates it; tests pass stores of their own and a cheap [params].
  new(
    this.home, {
    OpenFirebase? firebase,
    OpenMirror? mirror,
    this.params = Argon2Params.recommended,
  }) : _firebase = firebase ?? (() => _realFirebase(home)),
       _mirror = mirror ?? _realMirror;

  /// The files and the log.
  final WakeHome home;

  /// What a new key costs; only tests lower it.
  final Argon2Params params;

  final OpenFirebase _firebase;
  final OpenMirror _mirror;

  /// The logs of all devices on Firebase; null when they cannot be read.
  ///
  /// With [offline] the logs that were read last take their place then. With
  /// [throwRefused] a refused login is thrown.
  Future<List<Published>?> fetch({
    bool offline = false,
    bool throwRefused = false,
  }) async {
    final cache = LogsCache(home);
    if (!home.firebaseConfig.existsSync()) {
      home.log.info('No Firebase config at ${home.firebaseConfig.path}');
      return null;
    }
    final List<Published> published;
    RemoteStore? store;
    try {
      published = await _read(store = await _firebase());
    } on Exception catch (error) {
      home.log.info('Cannot read the phone on Firebase: $error');
      if (throwRefused &&
          error is FirebaseAuthError &&
          error.message.contains(': HTTP 4')) {
        throw SignInRefused(error.message);
      }
      return offline ? cache.read() : null;
    } finally {
      store?.close();
    }
    if (published.isEmpty) {
      home.log.info('Nothing is published on Firebase yet');
      return null;
    }
    cache.write(published);
    return published;
  }

  /// The alarm that was set last, from Firebase, else from the mirror.
  Future<PublishedAlarm?> alarm() async {
    final published = await fetch();
    final alarm = published == null ? null : newestAlarm(published, home.log);
    return alarm ?? await _mirrorAlarm();
  }

  Future<PublishedAlarm?> _mirrorAlarm() async {
    final token = mirrorToken(home);
    if (token == null) {
      home.log.info('No token for the mirror in ${home.syncConfig.path}');
      return null;
    }
    final store = _mirror(token);
    try {
      // Only the phone may make the header there. One of this PC would have
      // another salt, and no file that the phone sealed could be opened.
      final header = E2eLayout.of(oldPrefix).e2ePath;
      if (await store.getFileText(header) == null) {
        home.log.info('No sealed alarm on the mirror yet');
        return null;
      }
      return newestAlarm(await _read(store), home.log);
    } on Exception catch (error) {
      home.log.info('Cannot read the alarm on the mirror: $error');
      return null;
    } finally {
      store.close();
    }
  }

  /// The logs of all devices in [raw]. The folders are listed, as a phone that
  /// was set up again has a new name; without any, the first name is tried.
  Future<List<Published>> _read(RemoteStore raw) async {
    final state = await openEncryptedStore(
      store: raw,
      oldPrefix: oldPrefix,
      readPassphrase: () async => _textOf(home.syncPassword),
      params: params,
      keyCache: fileE2eKeyCache(home.state, oldPrefix),
      copyMemo: fileE2eCopyMemo(home.state, oldPrefix),
    );
    if (state is! E2eReady) {
      throw RemoteSyncError('the sealed files stay closed: ${_why(state)}');
    }
    final folder = E2eLayout.of(oldPrefix).prefix;
    Future<Published?> read(String device) async {
      final path = '$folder/$device/$_fileName';
      try {
        final text = await state.store.getFileText(path);
        return text == null ? null : (device, text);
      } on E2eDecryptError catch (error) {
        home.log.info('Cannot open $path: ${error.message}');
        return null;
      }
    }

    final published = [
      for (final device in await state.store.listDirectory(folder))
        ?await read(device),
    ];
    if (published.isEmpty) return [?await read('phone')];
    return published;
  }
}

String _why(E2eState state) => switch (state) {
  E2eLocked(reason: E2eLockReason.needsPassphrase) => 'no sync password here',
  E2eLocked(reason: E2eLockReason.wrongKey) => 'the sync password is wrong',
  _ => 'their header is broken',
};

/// The token for the mirror: our own, else the one that diet_guard keeps.
String? mirrorToken(WakeHome home) {
  final own = jsonOrNull(_textOf(home.syncConfig));
  if (own case {'token': final String token} when token.isNotEmpty) {
    return token;
  }
  final shared = _textOf(home.sharedToken);
  return shared.isEmpty ? null : shared;
}

String _textOf(File file) {
  try {
    return file.readAsStringSync().trim();
  } on FileSystemException {
    return '';
  }
}

Future<RemoteStore> _realFirebase(WakeHome home) async =>
    await firebaseClientForApp(
      _app,
      config: await loadFirebaseConfig(file: home.firebaseConfig),
      store: FileCredentialStore(
        File('${home.settings.path}/firebase_auth.json'),
      ),
      passwordFile: home.syncPassword,
    );

RemoteStore _realMirror(String token) => GitHubClient(
  owner: 'kuhyx',
  repo: 'syncs',
  token: token,
  httpClient: syncHttpClient(timeout: _timeout),
);
