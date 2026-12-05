import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import 'database_restore_check.dart';

/// A sync app's database (`Flutter/<app>/db/powersync.yaml`) and when its
/// newest nightly dump was made, as copied to this Mac by
/// `infra/backup/pull_database_dumps` into `~/Backups/postgres/<app>/`.
///
/// [lastBackupAt] is null when no dump of the database is on this Mac.
/// [dumpRunProblems] are this database's warnings from the server's latest
/// nightly dump run (`last_dump_status.json`: dump failed, or the dump did not
/// read back). [restoreCheck] is null until the weekly restore check has
/// covered the database.
class const SyncDatabaseBackup({
  required final String databaseName,
  final DateTime? lastBackupAt,
  final List<String> dumpRunProblems = const [],
  final DatabaseRestoreCheck? restoreCheck,
}) {
  /// Matches the pull app's own "newest dump is old" notice.
  static const Duration staleAfter = Duration(days: 2);

  static final String pulledDumpsRoot = path.join(
    Platform.environment['HOME'] ?? '',
    'Backups',
    'postgres',
  );

  bool get isStale =>
      lastBackupAt == null ||
      DateTime.now().difference(lastBackupAt!) > staleAfter;

  bool get hasProblem =>
      dumpRunProblems.isNotEmpty ||
      (restoreCheck != null && !restoreCheck!.passed);

  bool get needsAttention => isStale || hasProblem;

  /// Every project under a sync app's folder shares its database, so both
  /// `viant/apps/viant_ios` and `viant/apps/viant_macos` show `viant`.
  /// Null when the project is not part of a sync app.
  static Future<SyncDatabaseBackup?> findForProject({
    required String projectId,
    required String flutterRoot,
    required String macBackupsRoot,
  }) async {
    final String syncAppFolder = projectId.split('/').first;
    final powerSyncYaml = File(
      path.join(flutterRoot, syncAppFolder, 'db', 'powersync.yaml'),
    );
    if (!await powerSyncYaml.exists()) return null;
    return SyncDatabaseBackup(
      databaseName: syncAppFolder,
      lastBackupAt: await _newestDumpModifiedAt(
        Directory(path.join(macBackupsRoot, syncAppFolder)),
        databaseName: syncAppFolder,
      ),
      dumpRunProblems: await _dumpRunProblemsFor(syncAppFolder, macBackupsRoot),
      restoreCheck: await _restoreCheckFor(syncAppFolder, macBackupsRoot),
    );
  }

  static Future<Map<String, dynamic>?> _readStatusJson(
    String macBackupsRoot,
    String statusFileName,
  ) async {
    final statusFile = File(path.join(macBackupsRoot, statusFileName));
    if (!await statusFile.exists()) return null;
    return jsonDecode(await statusFile.readAsString()) as Map<String, dynamic>;
  }

  static Future<List<String>> _dumpRunProblemsFor(
    String databaseName,
    String macBackupsRoot,
  ) async {
    final Map<String, dynamic>? dumpStatusJson = await _readStatusJson(
      macBackupsRoot,
      'last_dump_status.json',
    );
    if (dumpStatusJson == null) return const [];
    return (dumpStatusJson['warnings'] as List<dynamic>)
        .cast<String>()
        .where((warning) => warning.startsWith('$databaseName: '))
        .toList();
  }

  static Future<DatabaseRestoreCheck?> _restoreCheckFor(
    String databaseName,
    String macBackupsRoot,
  ) async {
    final Map<String, dynamic>? restoreCheckJson = await _readStatusJson(
      macBackupsRoot,
      'last_restore_check.json',
    );
    if (restoreCheckJson == null) return null;
    for (final result in restoreCheckJson['results'] as List<dynamic>) {
      final Map<String, dynamic> resultJson = result as Map<String, dynamic>;
      if (resultJson['database'] != databaseName) continue;
      return DatabaseRestoreCheck(
        checkedAt: DateTime.parse(restoreCheckJson['finishedAt'] as String),
        outcome: resultJson['outcome'] as String,
      );
    }
    return null;
  }

  /// rsync keeps the server's mtime, so this is when the dump was written.
  static Future<DateTime?> _newestDumpModifiedAt(
    Directory dumpFolder, {
    required String databaseName,
  }) async {
    if (!await dumpFolder.exists()) return null;
    final dumpNamePattern = RegExp(
      '^${RegExp.escape(databaseName)}_\\d{4}-\\d{2}-\\d{2}\\.dump\$',
    );
    DateTime? newestModifiedAt;
    await for (final entity in dumpFolder.list(followLinks: false)) {
      if (entity is! File) continue;
      if (!dumpNamePattern.hasMatch(path.basename(entity.path))) continue;
      final DateTime modifiedAt = await entity.lastModified();
      if (newestModifiedAt == null || modifiedAt.isAfter(newestModifiedAt)) {
        newestModifiedAt = modifiedAt;
      }
    }
    return newestModifiedAt;
  }

  factory fromJson(Map<String, dynamic> json) {
    final lastBackupAtJson = json['lastBackupAt'];
    final restoreCheckJson = json['restoreCheck'] as Map<String, dynamic>?;
    return SyncDatabaseBackup(
      databaseName: json['databaseName'] as String,
      lastBackupAt: lastBackupAtJson is String
          ? DateTime.tryParse(lastBackupAtJson)
          : null,
      dumpRunProblems: (json['dumpRunProblems'] as List<dynamic>? ?? const [])
          .cast<String>(),
      restoreCheck: restoreCheckJson == null
          ? null
          : DatabaseRestoreCheck.fromJson(restoreCheckJson),
    );
  }

  Map<String, dynamic> toJson() => {
    'databaseName': databaseName,
    if (lastBackupAt != null)
      'lastBackupAt': lastBackupAt!.toUtc().toIso8601String(),
    if (dumpRunProblems.isNotEmpty) 'dumpRunProblems': dumpRunProblems,
    if (restoreCheck != null) 'restoreCheck': restoreCheck!.toJson(),
  };
}
