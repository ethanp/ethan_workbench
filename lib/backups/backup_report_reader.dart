import 'dart:io';
import 'dart:isolate';

import 'package:ethan_utils/ethan_utils.dart';
import 'package:path/path.dart' as path;

import 'backup_report.dart';
import 'mac_backups_folder.dart';
import 'postgres_dump.dart';
import 'sync_database_backup.dart';

/// What reading a dump gave: its tables, or why it could not be read.
class const _DumpContents({
  final List<DumpedTable> largestTablesFirst = const [],
  final String? unreadableReason,
});

/// Builds the [BackupReport] from the backups on this Mac.
class BackupReportReader({
  required final List<String> flutterRoots,
  required final MacBackupsFolder macBackupsFolder,
}) {
  /// By dump path and write time. A dump does not change once written, and
  /// reading one means decompressing all of it.
  Map<String, _DumpContents> _contentsByDump = {};

  Future<BackupReport> read() async {
    final Set<String> databaseNames = {};
    final Map<String, _DumpContents> contentsByCurrentDump = {};
    final List<AppBackup> apps = [];
    for (final flutterRoot in flutterRoots) {
      for (final syncAppFolder in await _foldersIn(flutterRoot)) {
        final SyncDatabaseBackup? database = await macBackupsFolder
            .backupOfSyncApp(syncAppFolder, flutterRoot: flutterRoot);
        if (database == null || !databaseNames.add(syncAppFolder)) continue;
        final File? dump = await macBackupsFolder.newestDumpOf(syncAppFolder);
        if (dump == null) {
          apps.add(AppBackup(database: database, tables: const []));
          continue;
        }
        final dumpKey = '${dump.path} ${database.lastBackupAt}';
        final _DumpContents contents =
            _contentsByDump[dumpKey] ?? await _readDump(dump.path);
        // A failed read is tried again next time.
        if (contents.unreadableReason == null) {
          contentsByCurrentDump[dumpKey] = contents;
        }
        apps.add(
          AppBackup(
            database: database,
            tables: contents.largestTablesFirst,
            unreadableReason: contents.unreadableReason,
          ),
        );
      }
    }
    _contentsByDump = contentsByCurrentDump;
    return BackupReport(
      apps: apps
        ..sort(
          (left, right) =>
              left.database.databaseName.compareTo(right.database.databaseName),
        ),
      lastRoundAt: await macBackupsFolder.lastRoundAt(),
      lastCopiedAt: await macBackupsFolder.lastCopiedAt(),
      lastRestoreCheckAt: await macBackupsFolder.lastRestoreCheckAt(),
      homeServerWarnings: (await macBackupsFolder.dumpRunWarnings()).whereL(
        (warning) =>
            !databaseNames.any((name) => warning.startsWith('$name: ')),
      ),
    );
  }

  Future<List<String>> _foldersIn(String flutterRoot) async {
    final root = Directory(flutterRoot);
    if (!await root.exists()) return const [];
    return [
      await for (final entity in root.list())
        if (entity is Directory) path.basename(entity.path),
    ];
  }

  /// Off the main isolate, which is also serving deploys.
  static Future<_DumpContents> _readDump(String dumpPath) {
    return Isolate.run(() {
      try {
        return _DumpContents(
          largestTablesFirst: PostgresDump.tablesIn(
            File(dumpPath).readAsBytesSync(),
          )..sort((left, right) => right.byteCount.compareTo(left.byteCount)),
        );
      } on FormatException catch (error) {
        return _DumpContents(unreadableReason: error.message);
      } on FileSystemException catch (error) {
        return _DumpContents(unreadableReason: error.message);
      }
    });
  }
}
