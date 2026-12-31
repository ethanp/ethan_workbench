import 'dart:io';

import 'package:path/path.dart' as path;

import 'platform_folders.dart';

/// Single source of truth for product / sync identity.
///
/// Folder name, Postgres role/DB, and compose stem must match [syncAppName].
/// See `RENAME.md` and the workspace `sync-app-identity` cursor rule.
abstract final class AppIdentity() {
  static const syncAppName = 'workbench';
  static const displayName = 'Workbench';

  /// Stable on-device PowerSync filename stem (survives product renames).
  static const localDatabaseStem = 'workbench';

  static const localDatabaseFileName = '${localDatabaseStem}_powersync.db';

  /// Same file the companion and daemon must share. On the Mac it is resolved
  /// from `HOME` without plugins, so the daemon can open it, and lives in
  /// Application Support: macOS asks before a program opens `~/Documents`, and
  /// the daemon waits on that question with nobody there to answer it.
  /// iOS apps get no `HOME`, so the phone asks for its Documents directory.
  static Future<String> resolveLocalDatabasePath() async {
    if (Platform.isIOS) {
      final documents = await appDocumentsDirectory();
      return path.join(documents.path, localDatabaseFileName);
    }
    final home = Platform.environment['HOME'];
    if (home == null || home.isEmpty) {
      throw StateError('HOME is unset; cannot resolve the PowerSync path');
    }
    return path.join(
      home,
      'Library/Application Support/com.ethan.workbench',
      localDatabaseFileName,
    );
  }
}
