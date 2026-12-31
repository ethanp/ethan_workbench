import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../tooling/this_process.dart';

/// Runs a package's whole suite as a few bundle files. Flutter compiles and
/// starts each test file on its own, which on Workbench was about 30 percent of
/// the suite's CPU. Files in a bundle share static state, so one that fails
/// bundled and passes alone is kept out of every later bundle, as
/// [unbundledList] records.
class const TestBundler(final File unbundledList) {
  static const _bundlesAtMost = 8;

  /// Widget tests apart from the rest: their binding answers real HTTP with 400,
  /// for every test in a bundle from the moment one file declares a widget test.
  /// Any `testWidgets…` name counts, wrappers such as
  /// `testWidgetsAtScreenshotMoment` included.
  static final _usesWidgetBinding = RegExp(
    r'\btestWidgets|TestWidgetsFlutterBinding',
  );

  /// A library annotation applies to a whole file, and a group cannot wait.
  static final _cannotBeGrouped = RegExp(
    r'^@[A-Za-z]|\bmain\s*\([^)]*\)\s*async\b|\bFuture(?:<[^>]*>)?\s+main\s*\(',
    multiLine: true,
  );

  Map<String, List<String>> _unbundledByProject() => unbundledList.existsSync()
      ? {
          for (final MapEntry(:key, :value) in (jsonDecode(
            unbundledList.readAsStringSync(),
          ) as Map<String, dynamic>).entries)
            key: (value as List<dynamic>).cast<String>(),
        }
      : {};

  /// Keeps [files] of [project] out of every later bundle.
  void keepUnbundled(String project, Iterable<String> files) {
    final Map<String, List<String>> byProject = _unbundledByProject();
    byProject[project] = {...?byProject[project], ...files}.toList()..sort();
    unbundledList.parent.createSync(recursive: true);
    unbundledList.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(byProject)}\n',
    );
  }

  String _source(
    String packageFolder,
    String bundleFolder,
    List<String> files,
  ) {
    final imports = [
      for (final (index, file) in files.indexed)
        "import '${path.relative(path.join(packageFolder, file), from: bundleFolder)}' as file$index;",
    ];
    final groups = [
      for (final (index, file) in files.indexed)
        "  _testFile('$file', '${path.join(packageFolder, file)}', file$index.main);",
    ];
    return '''
import 'package:flutter_test/flutter_test.dart';

${imports.join('\n')}

void main() {
${groups.join('\n')}
}

/// Goldens are found beside the file that names them, as when it runs alone.
void _testFile(String name, String path, void Function() declareTests) {
  group(name, () {
    late GoldenFileComparator bundleComparator;
    setUpAll(() {
      bundleComparator = goldenFileComparator;
      goldenFileComparator = LocalFileComparator(Uri.file(path));
    });
    tearDownAll(() => goldenFileComparator = bundleComparator);
    declareTests();
  });
}
''';
  }

  /// Writes the bundles for the whole suite of [packageFolder]. Null when the
  /// suite runs as it is: a `flutter_test_config.dart` would not reach a
  /// bundle, or nothing would be bundled.
  TestBundles? write(String packageFolder, {required String project}) {
    final testFolder = Directory(path.join(packageFolder, 'test'));
    if (!testFolder.existsSync()) return null;
    final List<String> entries = [
      for (final entry in testFolder.listSync(recursive: true))
        if (entry is File) path.relative(entry.path, from: packageFolder),
    ];
    if (entries.any((file) => file.endsWith('flutter_test_config.dart'))) {
      return null;
    }
    final Set<String> unbundled = {...?_unbundledByProject()[project]};
    final alone = <String>[];
    final widgetFiles = <String>[];
    final plainFiles = <String>[];
    for (final file
        in entries.where((file) => file.endsWith('_test.dart')).toList()
          ..sort()) {
      final String source = File(path.join(packageFolder, file))
          .readAsStringSync();
      if (unbundled.contains(file) || _cannotBeGrouped.hasMatch(source)) {
        alone.add(file);
      } else {
        (_usesWidgetBinding.hasMatch(source) ? widgetFiles : plainFiles).add(
          file,
        );
      }
    }
    final int bundledCount = widgetFiles.length + plainFiles.length;
    if (bundledCount <= _bundlesAtMost) return null;

    final allBundles = Directory(
      path.join(packageFolder, '.dart_tool', 'test_bundles'),
    );
    if (allBundles.existsSync()) {
      for (final earlier in allBundles.listSync()) {
        final int? processId = int.tryParse(path.basename(earlier.path));
        if (processId == null || !isProcessAlive(processId)) {
          earlier.deleteSync(recursive: true);
        }
      }
    }
    final bundleFolder = Directory(path.join(allBundles.path, '$pid'))
      ..createSync(recursive: true);
    final bundles = <String, List<String>>{};
    for (final (kind, files) in [
      ('widget', widgetFiles),
      ('plain', plainFiles),
    ]) {
      if (files.isEmpty) continue;
      final int count = (_bundlesAtMost * files.length / bundledCount)
          .round()
          .clamp(1, files.length);
      for (var bundle = 0; bundle < count; bundle++) {
        final List<String> held = [
          for (final (index, file) in files.indexed)
            if (index % count == bundle) file,
        ];
        final bundleFile = File(
          path.join(bundleFolder.path, '${kind}_bundle_${bundle}_test.dart'),
        )..writeAsStringSync(_source(packageFolder, bundleFolder.path, held));
        bundles[path.relative(bundleFile.path, from: packageFolder)] = held;
      }
    }
    return TestBundles(bundleFolder, bundles, alone);
  }
}

/// A suite written as bundles.
class const TestBundles(
  final Directory _folder,

  /// The test files each bundle holds, both relative to the package.
  final Map<String, List<String>> bundles,

  /// The test files run as they are, beside the bundles.
  final List<String> alone,
) {
  /// What to hand `flutter test`.
  List<String> get targets => [...bundles.keys, ...alone];

  /// Every test file of the suite.
  List<String> get testFiles => [
    for (final files in bundles.values) ...files,
    ...alone,
  ];

  void remove() {
    if (_folder.existsSync()) _folder.deleteSync(recursive: true);
  }
}
