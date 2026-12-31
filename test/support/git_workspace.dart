import 'dart:io';

import 'package:path/path.dart' as path;

/// A throwaway `Active/`: a folder of small git repos.
class GitWorkspace {
  final String root = Directory.systemTemp
      .createTempSync('git_workspace_')
      .resolveSymbolicLinksSync();

  void delete() => Directory(root).deleteSync(recursive: true);

  String at(String file) => path.join(root, file);

  String git(String folder, List<String> arguments) {
    final ProcessResult result = Process.runSync('git', [
      '-C',
      at(folder),
      ...arguments,
    ]);
    if (result.exitCode != 0) {
      throw StateError('git ${arguments.join(' ')}: ${result.stderr}');
    }
    return (result.stdout as String).trim();
  }

  void write(String file, String text) => File(at(file))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  String read(String file) => File(at(file)).readAsStringSync();

  bool exists(String file) =>
      FileSystemEntity.typeSync(at(file)) != FileSystemEntityType.notFound;

  void commit(String folder, String message) {
    git(folder, ['add', '.']);
    git(folder, ['commit', '-qm', message]);
  }

  void repo(String folder, Map<String, String> files) {
    Directory(at(folder)).createSync(recursive: true);
    git(folder, ['init', '-q', '-b', 'main']);
    git(folder, ['config', 'user.name', 'Test']);
    git(folder, ['config', 'user.email', 'test@example.com']);
    for (final MapEntry(key: file, value: text) in files.entries) {
      write(path.join(folder, file), text);
    }
    commit(folder, 'first');
  }

  /// The names in a folder, sorted.
  List<String> names(String folder) => [
    for (final entry in Directory(at(folder)).listSync(followLinks: false))
      path.basename(entry.path),
  ]..sort();
}
