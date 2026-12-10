// Sync login mirror restoration from external storage (survives uninstall).
//
// This module handles the sync login mirror that crdt_sync_flutter 0.10.0+
// writes to the shared kuhy-sync folder on external storage so it survives an
// app uninstall.
// On Android, if the mirror is unavailable, we request MANAGE_EXTERNAL_STORAGE
// (all-files access) once and retry. The "asked" state is persisted in
// shared_preferences so we don't prompt again.

import 'dart:io' show Platform;

import 'package:crdt_sync_flutter/crdt_sync_flutter.dart'
    show LoginMirrorResult, syncLoginMirror;
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _kAllFilesAskedKey = 'sync_login_all_files_asked';

/// Restores the sync login from the external storage mirror.
///
/// - Calls [mirror] to read the login mirror.
/// - If it returns [LoginMirrorResult.unavailable] AND we haven't asked for
///   all-files access before (persisted in shared_preferences), requests
///   [Permission.manageExternalStorage] once and retries [mirror].
/// - No-op on non-Android platforms ([isAndroid] guard, injectable for tests).
/// - Never throws; any error from [mirror] or the permission request is
///   swallowed.
Future<void> restoreSyncLogin({
  Future<LoginMirrorResult> Function()? mirror,
  Future<PermissionStatus> Function()? requestAllFiles,
  Future<bool> Function()? isAndroid,
  Future<SharedPreferences> Function()? getPrefs,
}) async {
  mirror ??= syncLoginMirror;
  requestAllFiles ??= Permission.manageExternalStorage.request;
  isAndroid ??= () async => Platform.isAndroid;
  getPrefs ??= SharedPreferences.getInstance;
  // No-op on non-Android platforms.
  if (!await isAndroid()) {
    return;
  }

  try {
    final result = await mirror();
    if (result != LoginMirrorResult.unavailable) {
      return;
    }
  } on Object catch (_) {
    // Swallow any error from mirror.
    return;
  }

  // Mirror unavailable; check if we've already asked for all-files access.
  SharedPreferences? prefs;
  final bool alreadyAsked;
  try {
    prefs = await getPrefs();
    alreadyAsked = prefs.getBool(_kAllFilesAskedKey) ?? false;
  } on Object {
    // Swallow any prefs failure; don't throw into main().
    return;
  }
  if (alreadyAsked) {
    return;
  }

  // Request all-files access once.
  try {
    await requestAllFiles();
  } on Object catch (_) {
    // Swallow any error from permission request.
  }

  // Persist that we've asked, so we don't ask again on subsequent launches.
  try {
    await prefs.setBool(_kAllFilesAskedKey, true);
  } on Object catch (_) {
    // Swallow any prefs write failure.
  }

  // Retry the mirror after the permission request.
  try {
    await mirror();
  } on Object catch (_) {
    // Swallow any error from the retry.
  }
}
