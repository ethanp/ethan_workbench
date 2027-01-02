import 'dart:convert';
import 'dart:typed_data';

import 'package:powersync/sqlite_async.dart';

import '../mac_status/mac_status_kind.dart';
import 'synced_workbench_data.dart';

/// Reads what the daemon's `MacStatusPublisher` writes, out of this device's
/// copy of its tables.
class PublishedStatusTables(final SqliteConnection _statusTables) {
  Map<MacStatusKind, int> _changedAtByKind = const {};
  Map<String, Uint8List>? _icons;

  /// Null when the Mac has not published [kind], or it has not come down yet.
  Future<PublishedStatus?> published(MacStatusKind kind) async {
    final statusRow = await _statusTables.getOptional(
      'SELECT report, changed_at FROM mac_status WHERE id = ?',
      [kind.name],
    );
    if (statusRow == null) return null;
    return PublishedStatus(
      report: jsonDecode(statusRow['report'] as String) as Map<String, dynamic>,
      changedAt: DateTime.fromMillisecondsSinceEpoch(
        statusRow['changed_at'] as int,
      ),
    );
  }

  /// The kinds written since this was last asked; the first time, all.
  Future<Set<MacStatusKind>> kindsWrittenSinceLastAsked() async {
    final statusRows = await _statusTables.getAll(
      'SELECT id, changed_at FROM mac_status',
    );
    final Map<MacStatusKind, int> changedAtByKind = {
      for (final statusRow in statusRows)
        ?MacStatusKind.named(statusRow['id']): statusRow['changed_at'] as int,
    };
    final Set<MacStatusKind> written = {
      for (final MapEntry(key: kind, value: changedAt)
          in changedAtByKind.entries)
        if (_changedAtByKind[kind] != changedAt) kind,
    };
    _changedAtByKind = changedAtByKind;
    return written;
  }

  /// By project id. Kept until [forgetIcons], so that the same picture is the
  /// same object, which Flutter then decodes once.
  Future<Map<String, Uint8List>> icons() async {
    if (_icons case final Map<String, Uint8List> icons) return icons;
    final iconRows = await _statusTables.getAll(
      'SELECT id, png_base64 FROM project_icons WHERE png_base64 IS NOT NULL',
    );
    return _icons = {
      for (final iconRow in iconRows)
        iconRow['id'] as String: base64Decode(iconRow['png_base64'] as String),
    };
  }

  void forgetIcons() => _icons = null;
}
