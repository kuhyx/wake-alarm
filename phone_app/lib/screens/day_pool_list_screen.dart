import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wake_alarm_sync/services/free_day_pool.dart';
import 'package:wake_alarm_sync/services/sick_day_pool.dart';

/// Which pool a [DayPoolListScreen] lists.
enum DayPoolKind {
  /// The shared free-day pool.
  free(Icons.event_available, 'Free-days', spoken: 'Free days'),

  /// The shared sick-day pool.
  sick(Icons.sick_outlined, 'Sick-days', spoken: 'Sick days');

  const DayPoolKind(this.icon, this.tooltip, {required this.spoken});

  /// The app-bar glyph, as on the phone's home screen.
  final IconData icon;

  /// Spoken label.
  final String spoken;

  /// One-word tooltip.
  final String tooltip;
}

/// The desktop's free-day or sick-day screen: a read-only list.
///
/// No mark, no release, no sync push: desktop never writes. Days are marked
/// on the phone or with the PC CLIs (`freedays`, `sickdays`) and arrive
/// with the graph's next pull, which merges them into the local pool this
/// reads.
class DayPoolListScreen extends StatefulWidget {
  /// Creates the list for [kind]; [readDays] is the test seam.
  const DayPoolListScreen(this.kind, {this.readDays, super.key});

  /// Which pool.
  final DayPoolKind kind;

  /// Reads the pool's ISO dates; defaults to the on-disk pool.
  final Future<List<String>> Function()? readDays;

  @override
  State<DayPoolListScreen> createState() => _DayPoolListScreenState();
}

class _DayPoolListScreenState extends State<DayPoolListScreen> {
  List<String>? _days;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<List<String>> _read() async => switch (widget.kind) {
    DayPoolKind.free => (await FreeDayPool.open()).freeIsoDates(),
    DayPoolKind.sick => (await SickDayPool.open()).sickIsoDates(),
  };

  Future<void> _load() async {
    List<String> days;
    try {
      days = await (widget.readDays ?? _read)();
    } on Object {
      days = const [];
    }
    if (!mounted) return;
    setState(() => _days = [...days]..sort((a, b) => b.compareTo(a)));
  }

  @override
  Widget build(BuildContext context) {
    final days = _days;
    return AppPage(
      name: widget.kind.spoken,
      body: days == null
          ? const Center(child: AppProgress())
          : days.isEmpty
          ? Center(child: Icon(widget.kind.icon, size: 48))
          : ListView(
              key: const Key('day-pool-list'),
              // Room for the back button a window draws in the corner.
              padding: AppPage.room,
              children: [
                for (final day in days)
                  ListTile(leading: Icon(widget.kind.icon), title: Text(day)),
              ],
            ),
    );
  }
}
