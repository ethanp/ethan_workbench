import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

/// When the Dashboard was last looked at, on any device, and so the mark its
/// **Since** section starts from.
class DashboardLooks({required final String folder}) {
  /// A look this soon after the last one is the same visit, and keeps its mark.
  static const _sameVisit = Duration(minutes: 30);

  File get _recordFile => File(path.join(folder, 'dashboard-look.json'));

  /// The mark a look at [now] would show: when the visit before it was. Null
  /// through the first visit.
  Future<DateTime?> markAt(DateTime now) async {
    if (!await _recordFile.exists()) return null;
    final record =
        jsonDecode(await _recordFile.readAsString()) as Map<String, dynamic>;
    final DateTime lookedAt = DateTime.parse(record['lookedAt'] as String);
    return now.difference(lookedAt) < _sameVisit
        ? DateTime.tryParse(record['mark'] as String? ?? '')
        : lookedAt;
  }

  /// Records a look at [now] and returns the mark it shows.
  Future<DateTime?> look(DateTime now) async {
    final DateTime? mark = await markAt(now);
    await Directory(folder).create(recursive: true);
    await File('${_recordFile.path}.writing').writeAsString(
      jsonEncode({
        'mark': mark?.toUtc().toIso8601String(),
        'lookedAt': now.toUtc().toIso8601String(),
      }),
    );
    await File('${_recordFile.path}.writing').rename(_recordFile.path);
    return mark;
  }
}
