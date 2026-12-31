import 'dart:io';

import 'package:ethan_utils/headless.dart';
import 'package:path/path.dart' as path;

/// The `workbench` checkout the CLI runs from, and its `.env`.
///
/// Imports nothing that needs Flutter: the CLI runs on the plain Dart VM
/// (`scripts/workbench`), where it fails to load.
class WorkbenchPackage(final Directory root) {
  late final Map<String, String> _envFileValues = readEnvFile(
    File(path.join(root.path, '.env')),
  );

  /// Finds the checkout by walking up from the current directory until a
  /// `pubspec.yaml` named `workbench`.
  factory locate() {
    var directory = Directory.current;
    for (var level = 0; level < 6; level++) {
      final pubspec = File(path.join(directory.path, 'pubspec.yaml'));
      if (pubspec.existsSync() &&
          pubspec.readAsStringSync().contains(
            RegExp(r'^name:\s*workbench\s*$', multiLine: true),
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
}
