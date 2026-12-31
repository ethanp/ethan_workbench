import 'dart:convert';
import 'dart:io';

/// The feedback a pass began to start a session for and the service may not
/// have heard of: when each was begun, in ms, by feedback id, kept in the file
/// at [file]. Not safe for two passes at once.
class const UnreportedStarts(final String file) {
  Map<String, int> _all() => File(file).existsSync()
      ? (jsonDecode(File(file).readAsStringSync()) as Map<String, dynamic>)
            .cast<String, int>()
      : {};

  int? begunAt(String id) => _all()[id];

  void begin(String id) =>
      _save({..._all(), id: DateTime.now().millisecondsSinceEpoch});

  void forget(Iterable<String> ids) {
    final Map<String, int> all = _all();
    if (!ids.any(all.containsKey)) return;
    _save(all..removeWhere((id, _) => ids.contains(id)));
  }

  /// Renamed into place, so a pass killed here leaves the file whole.
  void _save(Map<String, int> starts) {
    File('$file.next')
      ..writeAsStringSync(jsonEncode(starts))
      ..renameSync(file);
  }
}
