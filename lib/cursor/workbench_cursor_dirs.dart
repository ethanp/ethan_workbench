import 'dart:io';

import 'package:path/path.dart' as path;

/// Shared on-disk mirror roots for Cursor (workspace `.workbench` + app support).
abstract final class WorkbenchCursorDirs() {
  static final List<Directory> _directories = [];
  static Future<void>? _resolveFuture;
  static var _resolveGeneration = 0;

  static List<Directory> get directories => List.unmodifiable(_directories);

  static Future<void> ensureResolved() {
    return _resolveFuture ??= _resolve();
  }

  /// Workspace `.workbench` (and any directories added after resolve).
  static Future<Directory> supportOrWorkbench() async {
    await ensureResolved();
    if (_directories.isNotEmpty) return _directories.first;
    return Directory(path.join(Directory.current.path, '.workbench'));
  }

  /// Test hook — resets cached resolution.
  static void resetForTest() {
    _resolveGeneration++;
    _resolveFuture = null;
    _directories.clear();
  }

  /// Creates the mirror directories off to the side and publishes them only
  /// if no reset happened meanwhile. Iterating [_directories] across the
  /// awaited `create` let a reset clear the list mid-loop (a "concurrent
  /// modification" error), and a stale resolve could otherwise repopulate the
  /// list with the previous package root after the reset.
  static Future<void> _resolve() async {
    final generation = _resolveGeneration;
    final workspaceWorkbench = _resolveWorkspaceWorkbenchDir();
    await workspaceWorkbench?.create(recursive: true);
    if (generation != _resolveGeneration) return;
    _directories
      ..clear()
      ..addAll([?workspaceWorkbench]);
  }

  static Directory? _resolveWorkspaceWorkbenchDir() {
    final fromEnv = Platform.environment['ETHAN_WORKBENCH_ROOT'];
    final packageRoots = <String>[
      if (fromEnv != null && fromEnv.isNotEmpty) fromEnv,
      Directory.current.path,
      if (Platform.environment['HOME'] case final home? when home.isNotEmpty)
        path.join(home, 'code/my-code/Active/Flutter/ethan_workbench'),
    ];

    for (final packageRoot in packageRoots) {
      final pubspec = File(path.join(packageRoot, 'pubspec.yaml'));
      if (!pubspec.existsSync()) continue;
      final pubspecText = pubspec.readAsStringSync();
      if (!pubspecText.contains('name: ethan_workbench')) continue;
      return Directory(path.join(packageRoot, '.workbench'));
    }
    return null;
  }

  static Future<void> _lastQueuedWrite = Future.value();

  /// Serialized: concurrent appends each open the file at the same end offset
  /// and overwrite each other, losing and splicing log chunks.
  static Future<void> writeSafely(
    File file,
    String contents, {
    bool append = false,
  }) {
    final queuedWrite = _lastQueuedWrite.then(
      (_) => _writeBestEffort(file, contents, append: append),
    );
    _lastQueuedWrite = queuedWrite;
    return queuedWrite;
  }

  static Future<void> _writeBestEffort(
    File file,
    String contents, {
    required bool append,
  }) async {
    try {
      await file.parent.create(recursive: true);
      await file.writeAsString(
        contents,
        mode: append ? FileMode.append : FileMode.write,
        flush: true,
      );
    } catch (_) {
      // Mirror is best-effort — never fail the session.
    }
  }
}
