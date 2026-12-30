import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:wake_alarm_sync/services/session_tag_settings.dart';

/// A live camera preview that reports the barcodes it reads, of any kind.
///
/// The reader ships inside the app (`CodeCamera.kt`): it works with no network
/// and with NFC broken. The light comes on by itself in a dark room. It is a
/// box in the page, not a screen of its own, so a re-ring still replaces the
/// session.
class CodeCamera extends StatefulWidget {
  /// Creates the preview; the camera runs for as long as it is on screen.
  const CodeCamera({required this.onCodes, super.key});

  /// Names the native preview, and with `/<view id>` its stream of codes.
  static const String viewType = 'wake_alarm/code_camera';

  /// Called with the ids of all codes in one camera frame, never empty.
  final ValueChanged<List<String>> onCodes;

  @override
  State<CodeCamera> createState() => _CodeCameraState();
}

class _CodeCameraState extends State<CodeCamera> {
  /// Whether the preview can show; null while the phone asks for permission.
  bool? _usable;
  StreamSubscription<Object?>? _codes;

  @override
  void initState() {
    super.initState();
    unawaited(_askPermission());
  }

  @override
  void dispose() {
    unawaited(_codes?.cancel());
    super.dispose();
  }

  Future<void> _askPermission() async {
    var granted = false;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        granted = await Permission.camera.request().isGranted;
      } on PlatformException {
        // The app is asking for something else right now; opening the preview
        // again asks again.
      }
    }
    if (mounted) setState(() => _usable = granted);
  }

  void _onViewCreated(int id) {
    _codes = EventChannel('${CodeCamera.viewType}/$id')
        .receiveBroadcastStream()
        .listen(
          _onFrame,
          onError: (Object _) => setState(() => _usable = false),
        );
  }

  void _onFrame(Object? frame) {
    if (frame is! List) return;
    final ids = <String>[
      for (final raw in frame.whereType<String>())
        if (raw.isNotEmpty) '${SessionTagSettings.codePrefix}$raw',
    ];
    if (ids.isNotEmpty) widget.onCodes(ids);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Point the camera at the backup code',
      child: AppPhoto(
        child: SizedBox(
          height: 280,
          child: switch (_usable) {
            null => null,
            true => AndroidView(
              viewType: CodeCamera.viewType,
              onPlatformViewCreated: _onViewCreated,
            ),
            false => const Center(
              child: Icon(
                Icons.no_photography,
                size: 48,
                semanticLabel: 'The camera is unavailable or not allowed',
              ),
            ),
          },
        ),
      ),
    );
  }
}
