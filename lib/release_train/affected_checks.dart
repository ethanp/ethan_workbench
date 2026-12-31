import 'dart:io';

import 'package:path/path.dart' as path;

import 'train_check.dart';

/// An app under `Flutter/` that a change reaches.
class const AffectedApp({
  required final String id,
  required final List<String> platforms,

  /// Changed itself, and not only through a shared package.
  required final bool hasOwnChange,
}) {
  factory fromJson(Map<String, dynamic> json) => AffectedApp(
    id: json['id'] as String,
    platforms: (json['platforms'] as List<dynamic>).cast<String>(),
    hasOwnChange: json['hasOwnChange'] as bool? ?? false,
  );

  /// The app [id] as the code at [root] has it, whether it changed or not.
  factory unchanged(String root, String id) => AffectedApp(
    id: id,
    platforms: [
      for (final platform in const ['macos', 'ios'])
        if (Directory(path.join(root, 'Flutter', id, platform)).existsSync())
          platform,
    ],
    hasOwnChange: false,
  );

  Map<String, Object> toJson() => {
    'id': id,
    'platforms': platforms,
    'hasOwnChange': hasOwnChange,
  };
}

/// Which checks to run and which apps to deploy for a set of changed files.
class const AffectedChecks({
  required final List<TrainCheck> checks,
  required final List<AffectedApp> apps,
}) {
  /// [changed] are paths under [root]. Each package reached is analyzed. Those
  /// changed themselves and the apps [asked] for (project ids) run their whole
  /// suite; the others only their smoke test, since every suite under a shared
  /// package holds a ship for many minutes. An app is also built for a platform
  /// whose native code or dependencies changed.
  static AffectedChecks of(
    String root,
    List<String> changed, {
    List<String> asked = const [],
  }) {
    final _CodeTree tree = _CodeTree(root);
    final List<String> packages = tree.dartPackages('', 4);
    final Map<String, List<String>> takes = {
      for (final folder in packages) folder: tree.pathDependencies(folder),
    };
    final Set<String> own = {
      for (final file in changed)
        if (_homeOf(file, packages.contains) case final String folder
            when tree.reachesFlutter(folder, file))
          folder,
    };
    final Set<String> reached = {...own};
    for (var grew = true; grew;) {
      grew = false;
      for (final folder in packages) {
        if (!reached.contains(folder) && takes[folder]!.any(reached.contains)) {
          grew = reached.add(folder);
        }
      }
    }
    final Set<String> tested = {...own, for (final id in asked) 'Flutter/$id'};
    final List<String> ordered = reached.toList()..sort();
    TrainCheck check(TrainCheckKind kind, String folder, String said) =>
        TrainCheck(
          kind: kind,
          folder: folder,
          label: '$said in $folder',
          needs: kind == TrainCheckKind.node
              ? null
              : _withDependencies(folder, takes, {}),
        );
    final List<TrainCheck> checks = [
      for (final folder in ordered)
        check(TrainCheckKind.analyze, folder, 'flutter analyze'),
      for (final folder in ordered)
        if (tested.contains(folder) &&
            Directory(path.join(root, folder, 'test')).existsSync())
          check(TrainCheckKind.test, folder, 'flutter test'),
      for (final folder in ordered)
        if (!tested.contains(folder) &&
            smokeTestFiles(path.join(root, folder)).isNotEmpty)
          check(TrainCheckKind.smoke, folder, 'smoke test'),
      for (final folder in tree.nodeTestFoldersReachedBy(changed))
        check(TrainCheckKind.node, folder, 'node --test'),
    ];
    final List<AffectedApp> apps = [
      for (final folder in reached)
        if (folder.startsWith('Flutter/'))
          if (AffectedApp.unchanged(root, folder.substring('Flutter/'.length))
              case final AffectedApp app when app.platforms.isNotEmpty)
            AffectedApp(
              id: app.id,
              platforms: app.platforms,
              hasOwnChange: own.contains(folder),
            ),
    ];
    // Last, being the slowest.
    for (final app in apps) {
      // Another app's native code and dependencies are not in this one's build.
      final Set<String> builtFrom = {
        ..._withDependencies('Flutter/${app.id}', takes, {}),
      };
      final List<String> changedInBuild = [
        for (final file in changed)
          if (builtFrom.contains(_homeOf(file, packages.contains))) file,
      ];
      for (final platform in app.platforms) {
        final bool isNativelyChanged = changedInBuild.any(
          (file) =>
              file.split('/').contains(platform) ||
              file.endsWith('pubspec.yaml'),
        );
        if (!isNativelyChanged) continue;
        checks.add(
          check(
            platform == 'ios'
                ? TrainCheckKind.buildIos
                : TrainCheckKind.buildMacos,
            'Flutter/${app.id}',
            'flutter build $platform',
          ),
        );
      }
    }
    return AffectedChecks(checks: checks, apps: apps);
  }

  /// The test files of the package in [folder] with a test tagged `smoke`: the
  /// one short test that stands for the suite when only what is under it
  /// changed.
  static List<String> smokeTestFiles(String folder) => [
    for (final file in _dartTestFiles(folder))
      if (RegExp(r"\btags:\s*'smoke'")
          .hasMatch(File(path.join(folder, file)).readAsStringSync()))
        file,
  ];

  /// The test files a run of [check] in [folder] takes, by their path from
  /// there. Empty for a check that is not of test files.
  static List<String> testFilesOf(TrainCheck check, String folder) {
    // Main may not have them yet.
    if (check.files case final List<String> files) {
      return [
        for (final file in files)
          if (File(path.join(folder, file)).existsSync()) file,
      ];
    }
    return switch (check.kind) {
      TrainCheckKind.smoke => smokeTestFiles(folder),
      TrainCheckKind.node => [
        if (Directory(folder).existsSync())
          for (final entry in Directory(folder).listSync())
            if (entry.path.endsWith('.test.mjs')) path.basename(entry.path),
      ]..sort(),
      TrainCheckKind.test => _dartTestFiles(folder),
      _ => const [],
    };
  }

  static List<String> _dartTestFiles(String folder) {
    final tests = Directory(path.join(folder, 'test'));
    if (!tests.existsSync()) return [];
    return [
      for (final entry in tests.listSync(recursive: true, followLinks: false))
        if (entry is File && entry.path.endsWith('_test.dart'))
          path.relative(entry.path, from: folder),
    ]..sort();
  }

  /// The nearest folder above [file] that [isHome] accepts.
  static String? _homeOf(String file, bool Function(String folder) isHome) {
    for (
      var folder = path.dirname(file);
      folder != '.';
      folder = path.dirname(folder)
    ) {
      if (isHome(folder)) return folder;
    }
    return null;
  }

  /// The package and all it takes by path, the taken ones first.
  static List<String> _withDependencies(
    String folder,
    Map<String, List<String>> takes,
    Set<String> seen,
  ) {
    if (!seen.add(folder)) return [];
    return [
      for (final taken in takes[folder] ?? const <String>[])
        ..._withDependencies(taken, takes, seen),
      folder,
    ];
  }
}

class const _CodeTree(final String root) {
  List<FileSystemEntity> _entries(String folder) {
    final directory = Directory(path.join(root, folder));
    return directory.existsSync()
        ? directory.listSync(followLinks: false)
        : const [];
  }

  Iterable<String> _subfolders(List<FileSystemEntity> entries) => entries
      .whereType<Directory>()
      .map((directory) => path.basename(directory.path))
      .where((name) => !name.startsWith('.') && name != 'build');

  /// Every folder under [folder] holding a pubspec.yaml.
  List<String> dartPackages(String folder, int depth) {
    final List<FileSystemEntity> entries = _entries(folder);
    return [
      if (entries.any((entry) => path.basename(entry.path) == 'pubspec.yaml'))
        folder,
      if (depth > 0)
        for (final name in _subfolders(entries))
          if (name != 'example')
            ...dartPackages(path.join(folder, name), depth - 1),
    ];
  }

  /// The packages the one in [folder] takes by path.
  List<String> pathDependencies(String folder) => [
    for (final match
        in RegExp(
          '''^\\s+path:\\s*["']?(\\.\\.?/[^\\s"'#]+)''',
          multiLine: true,
        ).allMatches(
          File(path.join(root, folder, 'pubspec.yaml')).readAsStringSync(),
        ))
      path.relative(
        path.normalize(path.join(root, folder, match.group(1))),
        from: root,
      ),
  ];

  List<String> _foldersWithNodeTests(String folder) {
    final List<FileSystemEntity> entries = _entries(folder);
    return [
      if (entries.any((entry) => entry.path.endsWith('.test.mjs'))) folder,
      for (final name in _subfolders(entries))
        if (name != 'node_modules')
          ..._foldersWithNodeTests(path.join(folder, name)),
    ];
  }

  /// Scripts import across folders, so one changed script runs every node test
  /// in its repo: a folder under `Flutter/`, or a top-level one.
  List<String> nodeTestFoldersReachedBy(List<String> changed) {
    final Set<String> repos = {
      for (final file in changed)
        if (file.endsWith('.mjs'))
          file.split('/').take(file.startsWith('Flutter/') ? 2 : 1).join('/'),
    };
    return [for (final repo in repos) ..._foldersWithNodeTests(repo)]..sort();
  }

  /// Whether a change to [file] can change what Flutter makes of its package:
  /// not a document or screenshot the app does not bundle, and not inside a
  /// folder of node scripts, which has tests of its own.
  bool reachesFlutter(String folder, String file) {
    final String inside = path.relative(file, from: folder);
    final String top = path.split(inside).first;
    if (const ['lib', 'test', 'assets'].contains(top)) return true;
    if (inside.endsWith('.md') || top == 'screenshots') {
      final pubspec = File(path.join(root, folder, 'pubspec.yaml'));
      final String manifest = pubspec.existsSync()
          ? pubspec.readAsStringSync()
          : '';
      return manifest.contains('- $inside') ||
          manifest.contains('- ${path.dirname(inside)}/');
    }
    return _foldersWithNodeTests(path.join(folder, top)).isEmpty;
  }
}
