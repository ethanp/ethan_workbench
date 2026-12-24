import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import 'database_restore_check.dart';
import 'sync_database_backup.dart';

/// `~/Backups/postgres/`: the home server's nightly dumps and the status files
/// beside them, as copied to this Mac by `infra/backup/pull_database_dumps`.
class const MacBackupsFolder(final String _root) {
  static final MacBackupsFolder ofThisMac = MacBackupsFolder(
    path.join(Platform.environment['HOME'] ?? '', 'Backups', 'postgres'),
  );

  /// The backup of the sync app in `Flutter/<syncAppFolder>/`, which is also
  /// its database's name. Null when the folder is not a sync app.
  Future<SyncDatabaseBackup?> backupOfSyncApp(
    String syncAppFolder, {
    required String flutterRoot,
  }) async {
    final powerSyncYaml = File(
      path.join(flutterRoot, syncAppFolder, 'db', 'powersync.yaml'),
    );
    if (!await powerSyncYaml.exists()) return null;
    return SyncDatabaseBackup(
      databaseName: syncAppFolder,
      // rsync keeps the server's mtime, so this is when the dump was written.
      lastBackupAt: await (await newestDumpOf(syncAppFolder))?.lastModified(),
      dumpRunProblems: [
        for (final warning in await dumpRunWarnings())
          if (warning.startsWith('$syncAppFolder: ')) warning,
      ],
      restoreCheck: await _restoreCheckOf(syncAppFolder),
    );
  }

  Future<File?> newestDumpOf(String databaseName) async {
    final dumpFolder = Directory(path.join(_root, databaseName));
    if (!await dumpFolder.exists()) return null;
    final dumpNamePattern = RegExp(
      '^${RegExp.escape(databaseName)}_\\d{4}-\\d{2}-\\d{2}\\.dump\$',
    );
    File? newestDump;
    await for (final entity in dumpFolder.list(followLinks: false)) {
      if (entity is! File) continue;
      if (!dumpNamePattern.hasMatch(path.basename(entity.path))) continue;
      // The name ends in the date, so the last name is the newest dump.
      if (newestDump == null || entity.path.compareTo(newestDump.path) > 0) {
        newestDump = entity;
      }
    }
    return newestDump;
  }

  /// When the last nightly round finished on the home server.
  Future<DateTime?> lastRoundAt() async =>
      _finishedAt(await _readStatus('last_dump_status.json'));

  /// What went wrong in the last nightly round: `<database>: dump failed`, or
  /// a line about the server itself.
  Future<List<String>> dumpRunWarnings() async {
    final Map<String, dynamic>? dumpStatus = await _readStatus(
      'last_dump_status.json',
    );
    return (dumpStatus?['warnings'] as List<dynamic>? ?? const [])
        .cast<String>();
  }

  Future<DateTime?> lastRestoreCheckAt() async =>
      _finishedAt(await _readStatus('last_restore_check.json'));

  /// The pull app touches this file each time it reaches the home server.
  Future<DateTime?> lastCopiedAt() async {
    final marker = File(path.join(_root, '.last_successful_pull'));
    if (!await marker.exists()) return null;
    return marker.lastModified();
  }

  Future<DatabaseRestoreCheck?> _restoreCheckOf(String databaseName) async {
    final Map<String, dynamic>? restoreCheck = await _readStatus(
      'last_restore_check.json',
    );
    if (restoreCheck == null) return null;
    for (final result in restoreCheck['results'] as List<dynamic>) {
      final Map<String, dynamic> resultJson = result as Map<String, dynamic>;
      if (resultJson['database'] != databaseName) continue;
      return DatabaseRestoreCheck(
        checkedAt: _finishedAt(restoreCheck)!,
        outcome: resultJson['outcome'] as String,
      );
    }
    return null;
  }

  static DateTime? _finishedAt(Map<String, dynamic>? status) =>
      switch (status?['finishedAt']) {
        final String iso8601 => DateTime.parse(iso8601),
        _ => null,
      };

  Future<Map<String, dynamic>?> _readStatus(String statusFileName) async {
    final statusFile = File(path.join(_root, statusFileName));
    if (!await statusFile.exists()) return null;
    return jsonDecode(await statusFile.readAsString()) as Map<String, dynamic>;
  }
}
