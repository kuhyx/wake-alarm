import 'package:crdt_sync_flutter/crdt_sync_flutter.dart'
    show LoginMirrorResult;
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wake_alarm_sync/services/sync_login_restore.dart';

const String kAllFilesAskedKey = 'sync_login_all_files_asked';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('mirror ok -> no permission request', () async {
    var mirrorCalled = false;
    var permissionRequested = false;

    await restoreSyncLogin(
      mirror: () async {
        mirrorCalled = true;
        return LoginMirrorResult.synced;
      },
      requestAllFiles: () async {
        permissionRequested = true;
        return PermissionStatus.granted;
      },
      isAndroid: () async => true,
    );

    expect(mirrorCalled, isTrue);
    expect(permissionRequested, isFalse);
  });

  test('unavailable first time -> asks once and re-syncs', () async {
    var mirrorCallCount = 0;
    var permissionRequested = false;

    await restoreSyncLogin(
      mirror: () async {
        mirrorCallCount++;
        return LoginMirrorResult.unavailable;
      },
      requestAllFiles: () async {
        permissionRequested = true;
        return PermissionStatus.granted;
      },
      isAndroid: () async => true,
    );

    expect(mirrorCallCount, equals(2));
    expect(permissionRequested, isTrue);
  });

  test('unavailable second launch -> does not ask again', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kAllFilesAskedKey, true);

    var mirrorCallCount = 0;
    var permissionRequested = false;

    // Second launch: should not request permission again
    await restoreSyncLogin(
      mirror: () async {
        mirrorCallCount++;
        return LoginMirrorResult.unavailable;
      },
      requestAllFiles: () async {
        permissionRequested = true;
        return PermissionStatus.granted;
      },
      isAndroid: () async => true,
    );

    // Only one mirror call (no retry), no permission request
    expect(mirrorCallCount, equals(1));
    expect(permissionRequested, isFalse);
  });

  test('non-Android -> nothing called', () async {
    var mirrorCalled = false;
    var permissionRequested = false;

    await restoreSyncLogin(
      mirror: () async {
        mirrorCalled = true;
        return LoginMirrorResult.synced;
      },
      requestAllFiles: () async {
        permissionRequested = true;
        return PermissionStatus.granted;
      },
      isAndroid: () async => false,
    );

    expect(mirrorCalled, isFalse);
    expect(permissionRequested, isFalse);
  });

  test('mirror throwing -> swallowed', () async {
    var permissionRequested = false;

    await restoreSyncLogin(
      mirror: () async {
        throw Exception('mirror failed');
      },
      requestAllFiles: () async {
        permissionRequested = true;
        return PermissionStatus.granted;
      },
      isAndroid: () async => true,
    );

    // Permission should not be requested because mirror throws
    // and we swallow it.
    expect(permissionRequested, isFalse);
  });

  test('prefs failing -> swallowed', () async {
    var permissionRequested = false;
    var mirrorCallCount = 0;

    await restoreSyncLogin(
      mirror: () async {
        mirrorCallCount++;
        return LoginMirrorResult.unavailable;
      },
      requestAllFiles: () async {
        permissionRequested = true;
        return PermissionStatus.granted;
      },
      isAndroid: () async => true,
      getPrefs: () async => throw Exception('x'),
    );

    // No throw, prefs failure is swallowed, permission not requested.
    expect(permissionRequested, isFalse);
    expect(mirrorCallCount, equals(1));
  });
}
