/// Routes the app's alarm channel to Dart, so the screens need no change.
library;

import 'dart:async';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:wake_alarm_sync/services/alarm_scheduler.dart';
import 'package:wake_alarm_sync/site/browser_phone.dart';

const StandardMethodCodec _codec = StandardMethodCodec();

/// The binding of the browser build.
class SiteBinding extends WidgetsFlutterBinding {
  /// The phone that answers the alarm channel, once it is built.
  static BrowserPhone? phone;

  /// Whether the visitor has tapped the page. A browser refuses, and logs an
  /// error for, any vibration before that.
  static bool touched = false;

  bool _laidOut = false;

  @override
  void initInstances() {
    super.initInstances();
    addPostFrameCallback((_) => _laidOut = true);
  }

  @override
  void handleViewFocusChanged(ViewFocusEvent event) {
    // The browser focuses the page before the first frame is laid out, and the
    // search for a widget to focus reads sizes that do not exist yet.
    if (_laidOut) {
      super.handleViewFocusChanged(event);
    } else {
      addPostFrameCallback((_) => super.handleViewFocusChanged(event));
    }
  }

  @override
  BinaryMessenger createBinaryMessenger() =>
      _PhoneMessenger(super.createBinaryMessenger());

  /// Delivers a tag tap to whichever screen listens.
  static void sendTag(String tagId) {
    ServicesBinding.instance.channelBuffers.push(
      AlarmScheduler.channelName,
      _codec.encodeMethodCall(MethodCall('onNfcTag', tagId)),
      (_) {},
    );
  }
}

class _PhoneMessenger extends BinaryMessenger {
  _PhoneMessenger(this._inner);

  final BinaryMessenger _inner;

  @override
  Future<ByteData?>? send(String channel, ByteData? message) {
    if (channel == SystemChannels.platform.name &&
        !SiteBinding.touched &&
        message != null &&
        const JSONMethodCodec().decodeMethodCall(message).method ==
            'HapticFeedback.vibrate') {
      return Future<ByteData?>.value();
    }
    final phone = SiteBinding.phone;
    if (channel != AlarmScheduler.channelName || phone == null) {
      return _inner.send(channel, message);
    }
    return phone
        .handle(_codec.decodeMethodCall(message))
        .then(_codec.encodeSuccessEnvelope);
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) {
    if (channel == AlarmScheduler.channelName) {
      SiteBinding.phone?.setTagHandler(attached: handler != null);
    }
    _inner.setMessageHandler(channel, handler);
  }

  @override
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    PlatformMessageResponseCallback? callback,
  ) =>
      // The deprecated member is part of the interface being wrapped.
      // ignore: deprecated_member_use
      _inner.handlePlatformMessage(channel, data, callback);
}
