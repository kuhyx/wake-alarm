import 'dart:async';

import 'package:crdt_sync_flutter/crdt_sync_flutter.dart'
    show E2ePassphraseButton;
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wake_alarm_sync/screens/day_pool_list_screen.dart';
import 'package:wake_alarm_sync/screens/ramp_graph_view.dart';
import 'package:wake_alarm_sync/services/desktop_pull.dart';
import 'package:wake_alarm_sync/services/platform_layer.dart';
import 'package:wake_alarm_sync/services/ramp_graph_data.dart';
import 'package:wake_alarm_sync/services/ramp_graph_service.dart';
import 'package:wake_alarm_sync/ui/cues.dart';
import 'package:wake_alarm_sync/ui/motion_route.dart';
import 'package:wake_alarm_sync/ui/said.dart';

/// How the ramp's ring time came down, and when it reaches 07:00.
///
/// Opened from the home tile on the phone; the desktop build's home. On the
/// phone the local stores are already synced by the home screen; on desktop
/// it first runs a read-only [DesktopPull] and shows where that stands
/// (not configured, signed out, locked, not synced) instead of an empty
/// chart.
class RampGraphScreen extends StatefulWidget {
  /// Creates the screen; the seams are for tests.
  const RampGraphScreen({
    this.layer,
    this.load,
    this.pull,
    this.now,
    super.key,
  });

  /// Platform layer; defaults to [PlatformLayer.current].
  final PlatformLayer? layer;

  /// Builds the graph from the local stores.
  final Future<RampGraph> Function(DateTime now)? load;

  /// The desktop pull; defaults to a real [DesktopPull].
  final DesktopPull? pull;

  /// The reference clock, for tests.
  final DateTime Function()? now;

  @override
  State<RampGraphScreen> createState() => _RampGraphScreenState();
}

class _RampGraphScreenState extends State<RampGraphScreen> {
  late final PlatformLayer _layer = widget.layer ?? PlatformLayer.current;
  late final DesktopPull _pull = widget.pull ?? DesktopPull();
  DesktopSyncStatus? _status;
  RampGraph? _graph;
  bool _busy = true;
  String _error = '';

  /// The passphrase dialog opens by itself once per visit, the first time
  /// the pull reports locked; after that it is the lock button's job.
  bool _askedPassphrase = false;
  final GlobalKey _lockKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    setState(() => _busy = true);
    if (_layer.isDesktop) {
      final status = await _pull.pull();
      if (!mounted) return;
      if (status != DesktopSyncStatus.synced) {
        setState(() {
          _status = status;
          _busy = false;
        });
        if (status == DesktopSyncStatus.locked && !_askedPassphrase) {
          _askedPassphrase = true;
          WidgetsBinding.instance.addPostFrameCallback((_) => _openUnlock());
        }
        return;
      }
      _status = status;
    }
    try {
      final now = widget.now?.call() ?? DateTime.now();
      final graph = await (widget.load ?? (n) => loadRampGraph(now: n))(now);
      if (!mounted) return;
      setState(() {
        _graph = graph;
        _busy = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _error = said(spoken: 'Graph unavailable: $e');
        _busy = false;
      });
    }
  }

  /// Presses the `crdt_sync_flutter` lock button, which owns the unlock
  /// dialog (private to that package) and the keyring write.
  void _openUnlock() {
    final root = _lockKey.currentContext;
    if (root == null || !mounted) return;
    VoidCallback? press;
    void visit(Element element) {
      final widget = element.widget;
      if (widget is IconButton) {
        press = widget.onPressed;
        return;
      }
      element.visitChildren(visit);
    }

    (root as Element).visitChildren(visit);
    press?.call();
  }

  Future<void> _signIn() async {
    setState(() => _busy = true);
    await _pull.signIn();
    await _refresh();
  }

  Widget _gate(DesktopSyncStatus status) {
    final retry = OutlinedButton.icon(
      key: const Key('ramp-retry'),
      onPressed: _busy ? null : () => unawaited(_refresh()),
      icon: const Icon(Icons.refresh),
      label: const Text('Retry'),
    );
    final (IconData icon, String? word, Widget? action) = switch (status) {
      DesktopSyncStatus.notConfigured => (
        Icons.cloud_off,
        'Unconfigured',
        null,
      ),
      DesktopSyncStatus.signedOut => (
        Icons.account_circle_outlined,
        null,
        FilledButton.icon(
          key: const Key('ramp-sign-in'),
          onPressed: _busy ? null : () => unawaited(_signIn()),
          icon: const Icon(Icons.login),
          label: const Text('Google'),
        ),
      ),
      DesktopSyncStatus.locked => (
        Icons.lock_outline,
        'Locked',
        E2ePassphraseButton(
          key: _lockKey,
          locked: true,
          onSaved: () => unawaited(_refresh()),
        ),
      ),
      DesktopSyncStatus.notSynced ||
      DesktopSyncStatus.synced => (Icons.sync_problem, 'Unsynced', retry),
    };
    return Center(
      key: const Key('ramp-gate'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48),
          if (word != null) ...[const SizedBox(height: 8), Text(word)],
          if (action != null) ...[const SizedBox(height: 16), action],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final graph = _graph;
    final Widget body;
    if (_busy && graph == null) {
      body = const Center(child: AppProgress());
    } else if (status != null && status != DesktopSyncStatus.synced) {
      body = _gate(status);
    } else if (graph == null) {
      body = Center(child: StatusCue(semanticLabel: _error));
    } else {
      body = RampGraphView(graph: graph);
    }
    return Scaffold(
      appBar: AppBar(
        actions: [
          if (_layer.isDesktop) ...[
            for (final kind in DayPoolKind.values)
              IconButton(
                icon: Icon(kind.icon, semanticLabel: kind.spoken),
                tooltip: kind.tooltip,
                onPressed: () => Navigator.push<void>(
                  context,
                  appRoute<void>(context, (_) => DayPoolListScreen(kind)),
                ),
              ),
            IconButton(
              icon: const Icon(Icons.sync, semanticLabel: 'Pull again'),
              tooltip: 'Sync',
              onPressed: _busy ? null : () => unawaited(_refresh()),
            ),
          ],
        ],
      ),
      body: body,
    );
  }
}
