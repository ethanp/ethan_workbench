import 'dart:io';

import 'package:path/path.dart' as path;

/// `{workbench}/.workbench/`: the deploy and local run logs and status that
/// coding agents read, and the state Workbench reads back.
abstract final class WorkbenchStateFolder() {
  static Directory? _foundFolder;

  /// Where saved state lives. Without a Workbench checkout on this machine it
  /// is `.workbench` under the current directory, which is not created here.
  static Future<Directory> directory() async =>
      _inCheckout() ??
      Directory(path.join(Directory.current.path, '.workbench'));

  /// Test hook: looks for the checkout again.
  static void resetForTest() => _foundFolder = null;

  /// Creates the folder the first time it is found.
  static Directory? _inCheckout() {
    if (_foundFolder != null) return _foundFolder;
    final fromEnv = Platform.environment['WORKBENCH_ROOT'];
    final packageRoots = <String>[
      if (fromEnv != null && fromEnv.isNotEmpty) fromEnv,
      Directory.current.path,
      if (Platform.environment['HOME'] case final home? when home.isNotEmpty)
        path.join(home, 'code/my-code/Active/Flutter/workbench'),
    ];

    for (final packageRoot in packageRoots) {
      final pubspec = File(path.join(packageRoot, 'pubspec.yaml'));
      if (!pubspec.existsSync()) continue;
      final pubspecText = pubspec.readAsStringSync();
      if (!pubspecText.contains('name: workbench')) continue;
      return _foundFolder = Directory(path.join(packageRoot, '.workbench'))
        ..createSync(recursive: true);
    }
    return null;
  }

  static Future<void> _lastQueuedWrite = Future.value();

  /// Writes a file in the folder, best effort: a failure is swallowed, and
  /// without a checkout nothing is written. Writes land in the order of the
  /// calls: concurrent appends would each open the file at the same end offset
  /// and overwrite each other, losing and splicing log chunks. The folder is
  /// the one there is at the call, however long the write then waits its turn.
  static Future<void> write(
    String relativePath,
    String contents, {
    bool append = false,
  }) {
    Directory? found;
    try {
      found = _inCheckout();
    } catch (_) {
      // These files only report on a run or deploy: never fail it.
    }
    final Directory? folder = found;
    if (folder == null) return Future.value();
    return _lastQueuedWrite = _lastQueuedWrite.then((_) async {
      try {
        final file = File(path.join(folder.path, relativePath));
        await file.parent.create(recursive: true);
        await file.writeAsString(
          contents,
          mode: append ? FileMode.append : FileMode.write,
          flush: true,
        );
      } catch (_) {
        // These files only report on a run or deploy: never fail it.
      }
    });
  }
}
