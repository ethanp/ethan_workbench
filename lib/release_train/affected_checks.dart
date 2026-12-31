import 'dart:io';

import 'package:path/path.dart' as path;

import 'affected_tests.dart';
import 'native_build_changes.dart';
import 'train_check.dart';

/// An app under `Flutter/` that a change reaches.
class const AffectedApp({
  required final String id,
  required final List<String> platforms,

  /// Changed itself, and not only through a shared package.
  required final bool hasOwnChange,
}) {
  /// Whether a landing deploys this app, given the project ids [asked] for: one
  /// that only takes a changed shared package gets it with its next deploy.
  bool isDeployedWith(List<String> asked) => hasOwnChange || asked.contains(id);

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
}

/// Which checks to run and which apps to deploy for a set of changed files.
class const AffectedChecks({
  required final List<TrainCheck> checks,
  required final List<AffectedApp> apps,

  /// The whole suites that [checks] run only part of, or none of.
  required final List<TrainCheck> partlyRunSuites,

  /// The folders of the apps whose dependencies may resolve differently than
  /// before the change.
  required final List<String> appsToResolve,
}) {
  /// [changed] are paths under [root]. Each package reached is analyzed. Those
  /// changed themselves and the apps [asked] for (project ids) run the test
  /// files that import what changed, or their whole suite when something changed
  /// that imports cannot trace to tests (see [AffectedTests]). Those with no
  /// such test file, and another shared package, run only their smoke test,
  /// since every suite under a shared package holds a ship for many minutes,
  /// and another app nothing more, as it is not deployed. An app that is
  /// deployed is also built for a platform whose native build the change reaches
  /// (see [NativeBuildChanges]), judged against [before] and the dependencies
  /// resolved in [root].
  static AffectedChecks of(
    String root,
    List<String> changed, {
    List<String> asked = const [],
    BeforeChange? before,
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
    TrainCheck check(TrainCheckKind kind, String folder) => TrainCheck(
      kind: kind,
      folder: folder,
      label: '${kind.said} in $folder',
      needs: kind == TrainCheckKind.node
          ? null
          : _withDependencies(folder, takes, {}),
    );
    final List<TrainCheck> partlyRunSuites = [];
    final Map<String, TrainCheck> suites = {
      for (final folder in ordered)
        if (tested.contains(folder) &&
            Directory(path.join(root, folder, 'test')).existsSync())
          if (check(TrainCheckKind.test, folder)
              case final TrainCheck wholeSuite)
            if (tree.suiteRun(
                  wholeSuite,
                  changed,
                  (file) => _homeOf(file, packages.contains),
                  notePartly: () => partlyRunSuites.add(wholeSuite),
                )
                case final TrainCheck suite)
              folder: suite,
    };
    final List<TrainCheck> checks = [
      for (final folder in ordered) check(TrainCheckKind.analyze, folder),
      ...suites.values,
      for (final folder in ordered)
        if (!suites.containsKey(folder) &&
            (tested.contains(folder) || !_isApp(root, folder)) &&
            smokeTestFiles(path.join(root, folder)).isNotEmpty)
          check(TrainCheckKind.smoke, folder),
      for (final folder in tree.nodeTestFoldersReachedBy(changed))
        check(TrainCheckKind.node, folder),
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
    final List<String> appsToResolve = [];
    for (final app in apps.where((app) => app.isDeployedWith(asked))) {
      // Another app's native code and dependencies are not in this one's build.
      final Set<String> builtFrom = {
        ..._withDependencies('Flutter/${app.id}', takes, {}),
      };
      final nativeChanges = NativeBuildChanges(
        root: root,
        appFolder: 'Flutter/${app.id}',
        changed: {
          for (final file in changed)
            if (_homeOf(file, packages.contains) case final String folder
                when builtFrom.contains(folder))
              file: folder,
        },
        before: before,
      );
      if (NativeBuildChanges.mayChangeDependencies(
        nativeChanges.changed.keys,
      )) {
        appsToResolve.add(nativeChanges.appFolder);
      }
      for (final platform in app.platforms) {
        if (!nativeChanges.reaches(platform)) continue;
        checks.add(
          check(
            platform == 'ios'
                ? TrainCheckKind.buildIos
                : TrainCheckKind.buildMacos,
            'Flutter/${app.id}',
          ),
        );
      }
    }
    return AffectedChecks(
      checks: checks,
      apps: apps,
      partlyRunSuites: partlyRunSuites,
      appsToResolve: appsToResolve,
    );
  }

  /// The apps a landing of this change deploys: those whose own code changed,
  /// and those [asked] for. One asked for deploys even when nothing changed
  /// under it, so that shipping again retries a failed deploy; Workbench skips
  /// an app it already installed. [root] holds the changed code.
  List<AffectedApp> appsToInstall(String root, List<String> asked) => [
    for (final app in apps)
      if (app.isDeployedWith(asked)) app,
    for (final id in asked.toSet())
      if (!apps.any((app) => app.id == id)) AffectedApp.unchanged(root, id),
  ];

  static bool _isApp(String root, String folder) =>
      folder.startsWith('Flutter/') &&
      AffectedApp.unchanged(
        root,
        folder.substring('Flutter/'.length),
      ).platforms.isNotEmpty;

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
    final String top = path.split(path.relative(file, from: folder)).first;
    if (const ['lib', 'test', 'assets'].contains(top)) return true;
    if (_isUnbundledDocument(folder, file)) return false;
    return _foldersWithNodeTests(path.join(folder, top)).isEmpty;
  }

  /// A document or screenshot that the app in [folder] does not bundle.
  bool _isUnbundledDocument(String folder, String file) {
    final String inside = path.relative(file, from: folder);
    final String top = path.split(inside).first;
    if (const ['lib', 'test', 'assets'].contains(top) ||
        !(inside.endsWith('.md') || top == 'screenshots')) {
      return false;
    }
    final String manifest = File(path.join(root, folder, 'pubspec.yaml'))
        .readAsStringSync();
    return !manifest.contains('- $inside') &&
        !manifest.contains('- ${path.dirname(inside)}/');
  }

  /// [suite], a run of a package's whole suite, narrowed to the test files that
  /// [changed] can affect. Null when it can affect none. Calls [notePartly]
  /// when that leaves some of the suite out.
  TrainCheck? suiteRun(
    TrainCheck suite,
    List<String> changed,
    String? Function(String file) packageOf, {
    required void Function() notePartly,
  }) {
    final List<String> builtFrom = suite.needs!;
    final List<String>? files =
        AffectedTests(
          root: root,
          package: suite.folder,
          builtFrom: builtFrom,
        ).reaching([
          for (final file in changed)
            if (packageOf(file) case final String package
                when builtFrom.contains(package) &&
                    !_isUnbundledDocument(package, file))
              (file: file, package: package),
        ]);
    if (files == null) return suite;
    notePartly();
    return files.isEmpty ? null : suite.withFiles(files);
  }
}
