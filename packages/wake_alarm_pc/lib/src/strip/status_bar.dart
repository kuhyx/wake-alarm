/// The block `morning_session` of i3blocks, which prints the first line of a
/// file here. systemd removes the folder when the service stops.
library;

import 'dart:io';

/// The status bar of this user.
class StatusBar {
  /// Creates it; tests pass folders of their own.
  new({
    required String home,
    required String runtime,
    Directory? processes,
    this.uid,
    void Function(int pid)? redraw,
  }) : file = File('$runtime/wake-alarm-strip/bar'),
       _script = File('$home/.config/i3blocks/morning_session.sh'),
       _processes = processes ?? Directory('/proc'),
       _redraw = redraw ?? _signal;

  /// What the block prints.
  final File file;

  /// Who must own the bar; null for everyone.
  final int? uid;

  final File _script;
  final Directory _processes;
  final void Function(int pid) _redraw;

  /// Whether a bar runs that can show the block.
  bool get isRunning => _script.existsSync() && _pids().isNotEmpty;

  /// Shows [text].
  void show(String text) {
    file.parent.createSync(recursive: true);
    File('${file.path}.part')
      ..writeAsStringSync('$text\n')
      ..renameSync(file.path);
    _pids().forEach(_redraw);
  }

  /// Hides the block.
  void clear() {
    if (file.existsSync()) file.deleteSync();
    _pids().forEach(_redraw);
  }

  List<int> _pids() => [
    for (final folder in _processes.listSync(followLinks: false))
      if (int.tryParse(folder.path.split('/').last) case final pid?)
        if (_isBar(folder.path)) pid,
  ];

  // A process may end at any time, so one that cannot be read is no bar.
  bool _isBar(String folder) {
    try {
      if (File('$folder/comm').readAsStringSync().trim() != 'i3blocks') {
        return false;
      }
      final owner = RegExp(
        r'^Uid:\s+(\d+)',
        multiLine: true,
      ).firstMatch(File('$folder/status').readAsStringSync());
      return uid == null || owner?[1] == '$uid';
    } on FileSystemException {
      return false;
    }
  }
}

// The number is the `signal=` of the block. Dart has no name for it.
void _signal(int pid) => Process.runSync('kill', ['-s', 'RTMIN+13', '$pid']);
