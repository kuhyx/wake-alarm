/// Routes the app's alarm channel to Dart, so the screens need no change.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:wake_alarm_sync/services/alarm_scheduler.dart';
import 'package:wake_alarm_sync/site/browser_phone.dart';

const StandardMethodCodec _codec = StandardMethodCodec();

/// The binding of the browser build.
class SiteBinding extends WidgetsFlutterBinding {
  /// The phone that answers the alarm channel, once it is built.
  static BrowserPhone? phone;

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
  // The deprecated member is part of the interface being wrapped.
  // ignore: deprecated_member_use
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    PlatformMessageResponseCallback? callback,
    // ignore: deprecated_member_use
  ) => _inner.handlePlatformMessage(channel, data, callback);
}
