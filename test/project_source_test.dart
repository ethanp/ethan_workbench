import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/line_age/project_source.dart';

void main() {
  test('without line_age.yaml, code in any language counts', () {
    final repo = _repoWith({
      'server.mjs': 'export {}\n',
      'Dockerfile': 'FROM node\n',
      'README.md': 'Hello\n',
      'package.json': '{}\n',
      'web/index.html': '<html></html>\n',
    });

    expect(ProjectSource.at(repo.path).countedRelativePaths, [
      'Dockerfile',
      'server.mjs',
      'web/index.html',
    ]);
  });

  test('without line_age.yaml, Flutter scaffolding does not count', () {
    final repo = _repoWith({
      'apps/phone/pubspec.yaml': 'name: phone\n',
      'apps/phone/analysis_options.yaml': 'include: x\n',
      'apps/phone/lib/main.dart': 'void main() {}\n',
      'apps/phone/lib/main.g.dart': '// generated\n',
      'apps/phone/ios/Runner/AppDelegate.swift': 'import UIKit\n',
      'apps/phone/db/001_initial.sql': 'SELECT 1;\n',
    });

    expect(ProjectSource.at(repo.path).countedRelativePaths, [
      'apps/phone/db/001_initial.sql',
      'apps/phone/lib/main.dart',
    ]);
  });

  test('files git ignores, and deleted files, do not count', () {
    final repo = _repoWith({
      '.gitignore': 'secret.py\n',
      'secret.py': 'pass\n',
      'kept.py': 'pass\n',
      'deleted.py': 'pass\n',
    });
    Process.runSync('git', ['add', '.'], workingDirectory: repo.path);
    File(path.join(repo.path, 'deleted.py')).deleteSync();

    final projectSource = ProjectSource.at(repo.path);
    expect(projectSource.countedRelativePaths, ['kept.py']);
    expect(projectSource.lineCountAsOfToday, 1);
  });
}

Directory _repoWith(Map<String, String> contentByPath) {
  final root = Directory.systemTemp.createTempSync('project_source_');
  addTearDown(() => root.deleteSync(recursive: true));
  Process.runSync('git', ['init'], workingDirectory: root.path);
  for (final MapEntry(key: relativePath, value: content)
      in contentByPath.entries) {
    File(path.join(root.path, relativePath))
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
  }
  return root;
}
