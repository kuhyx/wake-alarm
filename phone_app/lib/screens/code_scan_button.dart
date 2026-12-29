import 'package:material_ui/material_ui.dart';
import 'package:wake_alarm_sync/screens/code_camera.dart';
import 'package:wake_alarm_sync/services/session_tag_settings.dart';

/// Shown on a live leg: scans a room's backup barcode when its tag is dead.
class CodeScanButton extends StatefulWidget {
  /// Creates the button; it opens and closes its own camera preview.
  const CodeScanButton({required this.tags, required this.onCode, super.key});

  /// The registered barcodes; any other code in view is ignored.
  final SessionTagSettings tags;

  /// Called once with the id of the registered barcode that was read.
  final ValueChanged<String> onCode;

  @override
  State<CodeScanButton> createState() => _CodeScanButtonState();
}

class _CodeScanButtonState extends State<CodeScanButton> {
  bool _open = false;

  void _onCodes(List<String> ids) {
    if (!_open) return;
    for (final id in ids) {
      if (widget.tags.slotOf(id) == null) continue;
      setState(() => _open = false);
      widget.onCode(id);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (_open) ...<Widget>[
            CodeCamera(onCodes: _onCodes),
            const SizedBox(height: 12),
          ],
          FilledButton(
            key: const Key('session-scan-code'),
            onPressed: () => setState(() => _open = !_open),
            child: Icon(
              _open ? Icons.close : Icons.qr_code_scanner,
              semanticLabel: _open
                  ? 'Close the camera'
                  : 'Scan the backup code instead of the tag',
            ),
          ),
        ],
      ),
    );
  }
}
