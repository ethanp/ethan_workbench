import 'dart:ffi';
import 'dart:io';

import 'package:powersync_core/powersync_core.dart';
import 'package:powersync_core/sqlite3.dart';
import 'package:powersync_core/sqlite3_common.dart';
import 'package:powersync_core/sqlite3_open.dart' as sqlite_open;
import 'package:powersync_core/sqlite_async.dart';

/// Opens the ledger with the SQLite and PowerSync core of the installed
/// workbench app, from this process's own copies of them.
///
/// The daemon is a plain Dart program, which links neither: PowerSync finds no
/// core in the process, and SQLite resolves to the system library, which
/// refuses extensions.
///
/// Each connection isolate loads both libraries by path, and an install puts
/// new files at the installed app's paths. Loading those would put a second
/// SQLite in the process. The two cannot see each other's locks, so the new one
/// truncates the database's shared-memory index while the old one has it mapped,
/// and the process dies of a bus error.
class InstalledAppSqliteCopyOpenFactory({
  required super.path,
  required String copiesRootPath,
  String installedAppPath = '/Applications/workbench.app',
}) extends PowerSyncOpenFactory {
  /// Copies the libraries into `<copiesRootPath>/<pid>`, unless this process
  /// already has, and deletes everything else under [copiesRootPath]. Only the
  /// ledger's owner may construct this.
  ///
  /// Throws a [FileSystemException] when there is no app at [installedAppPath].
  this {
    Directory(_copiesDirectory).createSync(recursive: true);
    for (final entry in Directory(_copiesDirectory).parent.listSync()) {
      if (entry.path != _copiesDirectory) entry.deleteSync(recursive: true);
    }
    for (final library in [_sqliteLibrary, _powersyncCoreLibrary]) {
      final copy = File('$_copiesDirectory/$library');
      // Never replaced: a new file at this path would load as a second library.
      if (copy.existsSync()) continue;
      File('$installedAppPath/Contents/Frameworks/$library.framework/$library')
          .copySync('${copy.path}.partial')
          .renameSync(copy.path);
    }
  }

  static const _sqliteLibrary = 'CSQLite';
  static const _powersyncCoreLibrary = 'powersync-sqlite-core';

  final String _copiesDirectory = '$copiesRootPath/$pid';

  @override
  void enableExtension() => sqlite3.ensureExtensionLoaded(
    SqliteExtension.inLibrary(
      DynamicLibrary.open('$_copiesDirectory/$_powersyncCoreLibrary'),
      'sqlite3_powersync_init',
    ),
  );

  /// Runs in each connection isolate, so the SQLite override is set there.
  @override
  CommonDatabase open(SqliteOpenOptions options) {
    sqlite_open.open.overrideFor(
      sqlite_open.OperatingSystem.macOS,
      () => DynamicLibrary.open('$_copiesDirectory/$_sqliteLibrary'),
    );
    return super.open(options);
  }
}
