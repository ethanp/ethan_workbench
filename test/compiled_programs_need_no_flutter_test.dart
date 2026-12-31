import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

void main() {
  // These are compiled by plain Dart, where an import of Flutter fails to
  // build, which the analyzer and the other tests do not notice.
  for (final program in ['workbench_daemon', 'feedback_factory']) {
    test('$program imports nothing that needs Flutter', () {
      expect(_flutterImportsReachedFrom('bin/$program.dart'), isEmpty);
    });
  }
}

/// Each import of Flutter, `dart:ui` or a package that depends on Flutter in
/// what [programPath] reaches, as `file: uri`. Conditional imports are followed
/// to their default, which is what a program without `dart:ui` gets.
List<String> _flutterImportsReachedFrom(String programPath) {
  final File packageConfig = File('.dart_tool/package_config.json').absolute;
  final packages = {
    for (final package
        in (jsonDecode(packageConfig.readAsStringSync())['packages'] as List)
            .cast<Map<String, dynamic>>())
      package['name'] as String: packageConfig.parent.uri.resolve(
        '${package['rootUri']}/',
      ),
  };
  // Ethan's own packages depend on Flutter for their widgets; what matters is
  // which of their files are reached.
  bool isOwn(String packageName) =>
      packageName == 'workbench' || packageName.startsWith('ethan_');
  bool needsFlutter(String packageName) =>
      File.fromUri(packages[packageName]!.resolve('pubspec.yaml'))
          .readAsStringSync()
          .split('dev_dependencies:')
          .first
          .contains('sdk: flutter');

  final flutterImports = <String>[];
  final unread = [File(programPath).absolute.uri];
  final reached = <Uri>{...unread};
  while (unread.isNotEmpty) {
    final Uri fileUri = unread.removeLast();
    // A program that writes Dart holds imports in its strings.
    final String source = File.fromUri(fileUri)
        .readAsStringSync()
        .replaceAll(RegExp(r"""'''.*?'''""", dotAll: true), '');
    for (final directive in RegExp(
      r"^(?:import|export|part)\s+'([^']+)'",
      multiLine: true,
    ).allMatches(source)) {
      final Uri imported = Uri.parse(directive[1]!);
      final Uri next;
      if (imported.scheme == 'package') {
        final String packageName = imported.pathSegments.first;
        if (!isOwn(packageName)) {
          if (needsFlutter(packageName)) {
            flutterImports.add('${path.fromUri(fileUri)}: $imported');
          }
          continue;
        }
        next = packages[packageName]!.resolve(
          'lib/${imported.pathSegments.skip(1).join('/')}',
        );
      } else if (imported.scheme == 'dart') {
        if ('$imported' == 'dart:ui') {
          flutterImports.add('${path.fromUri(fileUri)}: $imported');
        }
        continue;
      } else {
        next = fileUri.resolveUri(imported);
      }
      if (reached.add(next)) unread.add(next);
    }
  }
  return flutterImports;
}
