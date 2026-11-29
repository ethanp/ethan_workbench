import 'dart:io';

import 'package:path/path.dart' as path;

/// The `ethan_workbench` checkout the CLI runs from, and its `.env`.
///
/// Imports only `dart:io` and `package:path`: the CLI runs under plain
/// `dart run`, where anything that pulls in Flutter fails to load.
class WorkbenchPackage(final Directory root) {
  late final Map<String, String> _envFileValues = _readEnvFile();

  /// Finds the checkout by walking up from the current directory until a
  /// `pubspec.yaml` named `ethan_workbench`.
  factory locate() {
    var directory = Directory.current;
    for (var level = 0; level < 6; level++) {
      final pubspec = File(path.join(directory.path, 'pubspec.yaml'));
      if (pubspec.existsSync() &&
          pubspec.readAsStringSync().contains(
            RegExp(r'^name:\s*ethan_workbench\s*$', multiLine: true),
          )) {
        return WorkbenchPackage(directory);
      }
      directory = directory.parent;
    }
    return WorkbenchPackage(Directory.current);
  }

  Directory get logDirectory => Directory(path.join(root.path, '.workbench'));

  /// `.env` first, then the process environment; empty values count as unset.
  String? env(String key) {
    final fromFile = _envFileValues[key];
    if (fromFile != null && fromFile.isNotEmpty) return fromFile;
    final fromProcess = Platform.environment[key];
    if (fromProcess != null && fromProcess.isNotEmpty) return fromProcess;
    return null;
  }

  Map<String, String> _readEnvFile() {
    final envFile = File(path.join(root.path, '.env'));
    if (!envFile.existsSync()) return {};
    final values = <String, String>{};
    for (final line in envFile.readAsLinesSync()) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
      final separator = trimmed.indexOf('=');
      if (separator <= 0) continue;
      var value = trimmed.substring(separator + 1).trim();
      final isQuoted =
          value.length >= 2 &&
          (value.startsWith('"') || value.startsWith("'")) &&
          value.endsWith(value[0]);
      if (isQuoted) value = value.substring(1, value.length - 1);
      values[trimmed.substring(0, separator).trim()] = value;
    }
    return values;
  }
}
