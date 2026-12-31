import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import 'feedback_copies.dart';
import 'git_checkout.dart';

/// What each copy of the code put on main that the factory has not finished:
/// `owed_landings/<copy>.json`. Shipping the copy again finds nothing new in
/// it, so without this a finisher cut off before it recorded the landing, or a
/// change sent back after it, would skip its migrations and deploys.
class const OwedLandings(
  /// `.release_train`.
  final String trainFolder,
) {
  File _file(String copyName) =>
      File(path.join(trainFolder, 'owed_landings', '$copyName.json'));

  List<Map<String, dynamic>> _read(String copyName) {
    final File file = _file(copyName);
    if (!file.existsSync()) return [];
    return (jsonDecode(file.readAsStringSync()) as List<dynamic>)
        .cast<Map<String, dynamic>>();
  }

  /// Replaced in one step, so that a train cut off here leaves it whole.
  void _write(String copyName, List<Map<String, dynamic>> landings) {
    final File file = _file(copyName)..parent.createSync(recursive: true);
    (File(
      '${file.path}.new',
    )..writeAsStringSync(jsonEncode(landings))).renameSync(file.path);
  }

  /// Call before main moves: [files] count only once [range]'s head is on it.
  void noteLanding(String copyName, CommitRange range, List<String> files) =>
      _write(copyName, [
        ..._read(copyName),
        {'repo': range.repo, 'head': range.head, 'files': files},
      ]);

  /// The owed files that reached main, by path under [codeRoot].
  Future<List<String>> filesOnMain(String copyName, String codeRoot) async {
    final Set<String> files = {};
    for (final landing in _read(copyName)) {
      if (landing['migrated'] case final String migrationPath) {
        files.remove(migrationPath);
        continue;
      }
      try {
        await GitCheckout(path.join(codeRoot, landing['repo'] as String)).run([
          'merge-base',
          '--is-ancestor',
          landing['head'] as String,
          'HEAD',
        ]);
      } on GitFailure catch (failure) {
        // 1: not on main. 128: the commit is gone, so it never got there.
        if (failure.exitCode == 1 || failure.exitCode == 128) continue;
        rethrow;
      }
      files.addAll((landing['files'] as List<dynamic>).cast<String>());
    }
    return files.toList()..sort();
  }

  /// Applying a migration twice can fail, so one that ran is owed no longer,
  /// until it lands again.
  void noteMigrated(String copyName, String migrationPath) => _write(copyName, [
    ..._read(copyName),
    {'migrated': migrationPath},
  ]);

  /// Whether [migrationPath] ran and has not landed again since.
  bool isMigrated(String copyName, String migrationPath) {
    final Map<String, dynamic>? latest = _read(copyName)
        .where(
          (landing) =>
              landing['migrated'] == migrationPath ||
              (landing['files'] as List<dynamic>? ?? const []).contains(
                migrationPath,
              ),
        )
        .lastOrNull;
    return latest?['migrated'] != null;
  }

  /// Nothing is left to do for what the copy landed. What migrated stays noted:
  /// an item of the copy still to be finished may name the same migration.
  void settle(String copyName) {
    if (!_file(copyName).existsSync()) return;
    _write(copyName, [
      for (final landing in _read(copyName))
        if (landing['migrated'] != null) landing,
    ]);
  }

  /// Drops all that is noted for a copy that is being removed.
  void forget(String copyName) {
    if (_file(copyName).existsSync()) _file(copyName).deleteSync();
  }
}
