import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:wake_alarm_sync/services/alarm_scheduler.dart';
import 'package:wake_alarm_sync/site_app.dart';

/// Which half of the app this platform runs.
///
/// One `main.dart` serves every platform. Android gets the real alarm: the
/// MethodChannel [AlarmScheduler], the ring, the session and the
/// enforcement code. Desktop (Linux, Windows, macOS) gets an
/// [AlarmScheduler] that does nothing and none of those routes: it shows the
/// ramp graph and read-only free/sick-day lists.
///
/// To ring on desktop later, give [PlatformLayer.desktop] a real scheduler
/// and set [hasAlarm]; nothing else branches on the platform.
enum PlatformLayer {
  /// The phone: arms, rings, gates the dismissal.
  android(hasAlarm: true),

  /// The PC: reads and plots, never arms and never publishes.
  desktop(hasAlarm: false);

  const PlatformLayer({required this.hasAlarm});

  /// The layer for the running platform.
  ///
  /// Keyed on [defaultTargetPlatform], not `dart:io`'s `Platform`, so a
  /// widget test (which runs on a Linux host but targets Android) keeps the
  /// phone layer, and `debugDefaultTargetPlatformOverride` can pick desktop.
  static PlatformLayer get current =>
      // A desktop browser is still the phone app in the public build.
      siteApp ? android : forTarget(defaultTargetPlatform);

  /// The layer for [target].
  static PlatformLayer forTarget(TargetPlatform target) => switch (target) {
    TargetPlatform.linux ||
    TargetPlatform.windows ||
    TargetPlatform.macOS => desktop,
    _ => android,
  };

  /// Whether this platform arms and rings the alarm (and so has the ring,
  /// session and enforcement routes, and writes to the sync store).
  final bool hasAlarm;

  /// Whether this is the read-only desktop build.
  bool get isDesktop => !hasAlarm;

  /// A scheduler for this platform: the real bridge, or the inert one.
  AlarmScheduler scheduler() => hasAlarm
      ? AlarmScheduler()
      : AlarmScheduler(channel: const InertAlarmChannel());
}

/// A channel that answers every call with null and sends nothing.
///
/// The desktop [AlarmScheduler]'s bridge: there is no Kotlin side to talk
/// to, and a real MethodChannel would throw `MissingPluginException`.
class InertAlarmChannel extends MethodChannel {
  /// Creates the inert channel under the real channel's name.
  const InertAlarmChannel() : super(AlarmScheduler.channelName);

  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) async => null;

  @override
  void setMethodCallHandler(
    Future<dynamic> Function(MethodCall call)? handler,
  ) {}
}
