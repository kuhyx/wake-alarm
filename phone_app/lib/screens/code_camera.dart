import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:wake_alarm_sync/services/session_tag_settings.dart';

/// A live camera preview that reports the barcodes it reads, of any kind.
///
/// The reader ships inside the app: it works with no network and with NFC
/// broken. The light comes on by itself in a dark room. It is a box in the
/// page, not a screen of its own, so a re-ring still replaces the session.
class CodeCamera extends StatefulWidget {
  /// Creates the preview; the camera runs for as long as it is on screen.
  const CodeCamera({required this.onCodes, super.key});

  /// Called with the ids of all codes in one camera frame, never empty.
  final ValueChanged<List<String>> onCodes;

  @override
  State<CodeCamera> createState() => _CodeCameraState();
}

class _CodeCameraState extends State<CodeCamera> {
  final MobileScannerController _camera = MobileScannerController(
    autoTorch: true,
  );

  @override
  void dispose() {
    unawaited(_camera.dispose());
    super.dispose();
  }

  void _onDetect(BarcodeCapture frame) {
    final ids = <String>[
      for (final code in frame.barcodes)
        if (code.rawValue case final raw? when raw.isNotEmpty)
          '${SessionTagSettings.codePrefix}$raw',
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
          child: MobileScanner(
            controller: _camera,
            onDetect: _onDetect,
            errorBuilder: (_, _) => const Center(
              child: Icon(
                Icons.no_photography,
                size: 48,
                semanticLabel: 'The camera is unavailable or not allowed',
              ),
            ),
          ),
        ),
      ),
    );
  }
}
