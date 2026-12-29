import 'package:material_ui/material_ui.dart';
import 'package:wake_alarm_sync/screens/code_camera.dart';
import 'package:wake_alarm_sync/services/session_tag_settings.dart';
import 'package:wake_alarm_sync/ui/dashed_slot.dart';

/// One room's backup barcode in Settings: the saved code, and its scan.
class SessionCodeRow extends StatefulWidget {
  /// Creates the row; the screen owns [open], one camera at a time.
  const SessionCodeRow({
    required this.slot,
    required this.code,
    required this.open,
    required this.onToggle,
    required this.onCode,
    super.key,
  });

  /// The room this code stands for.
  final SessionTagSlot slot;

  /// The saved code's id, or null when there is none.
  final String? code;

  /// Whether this row's camera is on.
  final bool open;

  /// Turns the camera on or off; null while another scan is running.
  final VoidCallback? onToggle;

  /// Called with the id of a code that read the same twice.
  final ValueChanged<String> onCode;

  @override
  State<SessionCodeRow> createState() => _SessionCodeRowState();
}

class _SessionCodeRowState extends State<SessionCodeRow> {
  List<String> _lastFrame = const <String>[];

  /// Takes a code only once two frames in a row agree on it: a misread saved
  /// here would show itself on the morning the tag is already dead.
  void _onCodes(List<String> ids) {
    final sure = ids.where(_lastFrame.contains).firstOrNull;
    _lastFrame = sure == null ? ids : const <String>[];
    if (sure != null && widget.open) widget.onCode(sure);
  }

  @override
  Widget build(BuildContext context) {
    final code = widget.code;
    final name = widget.slot.name;
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.qr_code, semanticLabel: 'Backup code for the $name'),
              const SizedBox(width: 12),
              Expanded(
                key: ValueKey<String>('content:code-$name'),
                child: code == null
                    ? const DashedSlot()
                    : Text(
                        code.substring(SessionTagSettings.codePrefix.length),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
              ),
              const SizedBox(width: 12),
              FilledButton(
                key: ValueKey<String>('scan-code-$name'),
                onPressed: widget.onToggle,
                child: Icon(
                  widget.open ? Icons.close : Icons.qr_code_scanner,
                  semanticLabel: widget.open
                      ? 'Close the camera'
                      : 'Scan a backup code for the $name',
                ),
              ),
            ],
          ),
          if (widget.open) ...<Widget>[
            const SizedBox(height: 12),
            CodeCamera(onCodes: _onCodes),
          ],
        ],
      ),
    );
  }
}
