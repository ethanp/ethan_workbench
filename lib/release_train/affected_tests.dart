import 'dart:io';

import 'package:path/path.dart' as path;

/// Which of one package's test files a change can affect, found by following
/// imports from each of them.
class AffectedTests({
  /// The folder the paths of packages and changed files are from.
  required final String root,

  /// The package whose tests these are.
  required final String package,

  /// [package] and every package it takes by path.
  required final List<String> builtFrom,
}) {
  static final _directive = RegExp(
    r'^\s*(?:import|export|part)\s[^;]*;',
    multiLine: true,
  );
  static final _quotedDartFile = RegExp('''["']([^"'\\n]+\\.dart)["']''');

  /// How a test or a script names a program it starts or reads.
  static final _program = RegExp(r'\bbin/[A-Za-z0-9_]+\.dart\b');
  static final _shellScript = RegExp(r'[A-Za-z0-9_./-]+\.sh\b');

  late final Map<String, String> _folderByPackageName = {
    for (final folder in builtFrom)
      if (RegExp(r'^name:\s*(\S+)', multiLine: true).firstMatch(
            File(path.join(root, folder, 'pubspec.yaml')).readAsStringSync(),
          )
          case final RegExpMatch name)
        name.group(1)!: folder,
  };

  final Map<String, List<String>> _importsByFile = {};

  /// The test files, by their path from [package], that reach one of [changed]:
  /// the files the change touches in the packages of [builtFrom], each by its
  /// path from [root] and that of its package. Null when something changed that
  /// imports cannot trace to tests, which only the whole suite answers.
  List<String>? reaching(List<({String file, String package})> changed) {
    final Set<String> traced = {};
    final Set<String> mustBeReached = {};
    for (final change in changed) {
      final String inside = path.relative(change.file, from: change.package);
      final String top = path.split(inside).first;
      final bool isDart = inside.endsWith('.dart');
      final bool isOwn = change.package == package;
      // What a taken package tests and runs is not part of this one.
      if (!isOwn && (top == 'test' || top == 'bin')) continue;
      // Flutter applies it to the tests without their importing it.
      if (path.basename(inside) == 'flutter_test_config.dart') return null;
      if (!isDart || !const ['lib', 'test', 'bin'].contains(top)) return null;
      traced.add(change.file);
      // A program or a test helper that no test imports may still be one that
      // a test runs some other way. A deleted one is run by none.
      if (top != 'lib' &&
          !inside.endsWith('_test.dart') &&
          File(path.join(root, change.file)).existsSync()) {
        mustBeReached.add(change.file);
      }
    }
    final List<String> affected = [];
    final Set<String> reachedByAny = {};
    for (final testFile in _testFiles()) {
      final Set<String> reached = _reachedFrom(path.join(package, testFile));
      if (!reached.any(traced.contains)) continue;
      affected.add(testFile);
      reachedByAny.addAll(reached);
    }
    return reachedByAny.containsAll(mustBeReached) ? affected : null;
  }

  List<String> _testFiles() {
    final tests = Directory(path.join(root, package, 'test'));
    if (!tests.existsSync()) return [];
    return [
      for (final entry in tests.listSync(recursive: true, followLinks: false))
        if (entry is File && entry.path.endsWith('_test.dart'))
          path.relative(entry.path, from: path.join(root, package)),
    ]..sort();
  }

  Set<String> _reachedFrom(String testFile) {
    final Set<String> reached = {testFile};
    final List<String> unread = [testFile];
    while (unread.isNotEmpty) {
      for (final imported in _importsOf(unread.removeLast())) {
        if (reached.add(imported)) unread.add(imported);
      }
    }
    return reached;
  }

  /// What [file] imports, exports or has as a part. A file among the tests
  /// also imports, in effect, each program it names.
  List<String> _importsOf(String file) => _importsByFile.putIfAbsent(file, () {
    final source = File(path.join(root, file));
    if (!source.existsSync()) return const [];
    final String code = source.readAsStringSync();
    return [
      for (final directive in _directive.allMatches(code))
        for (final quoted in _quotedDartFile.allMatches(directive.group(0)!))
          ?_fileNamedBy(quoted.group(1)!, from: file),
      if (path.isWithin(path.join(package, 'test'), file))
        ..._programsNamedIn(code, {}),
    ];
  });

  String? _fileNamedBy(String uri, {required String from}) {
    if (!uri.contains(':')) {
      return path.normalize(path.join(path.dirname(from), uri));
    }
    final Uri named = Uri.parse(uri);
    if (named.scheme != 'package') return null;
    final String? folder = _folderByPackageName[named.pathSegments.first];
    if (folder == null) return null;
    return path.joinAll([folder, 'lib', ...named.pathSegments.skip(1)]);
  }

  /// The programs [code] names, and those named by the shell scripts it names,
  /// which are how a test starts one.
  List<String> _programsNamedIn(
    String code,
    Set<String> readScripts, {
    String scriptFolder = '',
  }) => [
    for (final program in _program.allMatches(code))
      path.join(package, program.group(0)),
    for (final named in _shellScript.allMatches(code))
      if (_scriptNamed(named.group(0)!, beside: scriptFolder)
          case final String script when readScripts.add(script))
        ..._programsNamedIn(
          File(path.join(root, script)).readAsStringSync(),
          readScripts,
          scriptFolder: path.dirname(script),
        ),
  ];

  /// The script of [package] that [name] means: by its path from the package
  /// or from [root], or else by its file name in the folder [beside], as one
  /// script names the next.
  String? _scriptNamed(String name, {required String beside}) {
    for (final candidate in [
      path.join(package, name),
      name,
      if (beside.isNotEmpty) path.join(beside, path.basename(name)),
    ]) {
      if (path.isWithin(package, candidate) &&
          File(path.join(root, candidate)).existsSync()) {
        return candidate;
      }
    }
    return null;
  }
}
