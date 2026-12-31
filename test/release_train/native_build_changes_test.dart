import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/release_train/affected_checks.dart';
import 'package:workbench/release_train/native_build_changes.dart';

const _appPubspec = '''
environment:
  sdk: ^3.0.0
dependencies:
  shared:
    path: ../shared
''';
const _sharedPubspec = 'name: shared\nversion: 1.0.0\n';
const _pluginManifest = '''
flutter:
  plugin:
    platforms:
      ios:
        pluginClass: CameraPlugin
''';

void main() {
  late Directory root;

  /// The files as committed before the change.
  late Map<String, String> earlier;

  /// The packages pub has, by name and version.
  late Map<String, String> pubPackages;

  void write(String file, String text) => File(path.join(root.path, file))
    ..createSync(recursive: true)
    ..writeAsStringSync(text);

  /// Locks the app to [versions], with each package where pub would keep it.
  void lock(Map<String, String> versions) {
    write(
      'Flutter/app/pubspec.lock',
      [
        'packages:',
        for (final MapEntry(key: name, value: version) in versions.entries)
          '  $name:\n'
              '    dependency: transitive\n'
              '    description: {name: $name, url: "https://pub.dev"}\n'
              '    source: hosted\n'
              '    version: "$version"',
      ].join('\n'),
    );
    write(
      'Flutter/app/.dart_tool/package_config.json',
      jsonEncode({
        'packages': [
          for (final MapEntry(key: name, value: version) in versions.entries)
            {
              'name': name,
              'rootUri': Uri.directory(
                path.join(root.path, 'cache/hosted/pub.dev/$name-$version'),
              ).toString(),
            },
        ],
      }),
    );
  }

  void publish(String name, String version, [String manifest = '']) {
    pubPackages['$name-$version'] = manifest;
    write(
      'cache/hosted/pub.dev/$name-$version/pubspec.yaml',
      'name: $name\n$manifest',
    );
  }

  List<String> builds(
    List<String> changed, {
    Set<String> unresolved = const {},
    List<String> asked = const ['app'],
  }) => [
    for (final check in AffectedChecks.of(
      root.path,
      changed,
      asked: asked,
      before: BeforeChange(
        textOf: (file) => earlier[file],
        unresolvedApps: unresolved,
        pubCache: path.join(root.path, 'cache'),
      ),
    ).checks)
      if (check.kind.isBuild) check.kind.key,
  ];

  const both = ['build-macos', 'build-ios'];
  const sharedPubspec = 'Flutter/shared/pubspec.yaml';

  setUp(() {
    root = Directory.systemTemp.createTempSync('native_build_');
    pubPackages = {};
    write('Flutter/app/pubspec.yaml', _appPubspec);
    write('Flutter/app/macos/keep', '');
    write('Flutter/app/ios/keep', '');
    write(sharedPubspec, _sharedPubspec);
    publish('path', '1.0.0');
    lock({'path': '1.0.0'});
    earlier = {
      for (final file in [
        'Flutter/app/pubspec.yaml',
        'Flutter/app/pubspec.lock',
        sharedPubspec,
      ])
        file: File(path.join(root.path, file)).readAsStringSync(),
    };
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('a Dart-only dependency added to a shared package builds nothing', () {
    publish('riverpod', '3.0.0');
    write(
      sharedPubspec,
      '${_sharedPubspec}dependencies:\n  riverpod: ^3.0.0\n',
    );
    lock({'path': '1.0.0', 'riverpod': '3.0.0'});

    expect(builds([sharedPubspec]), isEmpty);
  });

  test('an app that only takes the change and is not asked for is not built '
      'or resolved', () {
    publish('camera', '1.0.0', _pluginManifest);
    lock({'path': '1.0.0', 'camera': '1.0.0'});

    expect(builds([sharedPubspec], asked: []), isEmpty);
    expect(
      AffectedChecks.of(root.path, [sharedPubspec]).appsToResolve,
      isEmpty,
    );
    // Its own change deploys it, so it is built.
    expect(builds([sharedPubspec, 'Flutter/app/ios/keep'], asked: []), [
      'build-ios',
    ]);
  });

  test('a plugin added, upgraded or removed builds its platforms', () {
    publish('camera', '1.0.0', _pluginManifest);
    publish('camera', '2.0.0', _pluginManifest);
    lock({'path': '1.0.0', 'camera': '1.0.0'});
    expect(builds([sharedPubspec]), ['build-ios']);

    earlier['Flutter/app/pubspec.lock'] = File(
      path.join(root.path, 'Flutter/app/pubspec.lock'),
    ).readAsStringSync();
    lock({'path': '1.0.0', 'camera': '2.0.0'});
    expect(builds(['Flutter/app/pubspec.lock']), ['build-ios']);

    lock({'path': '1.0.0'});
    expect(builds([sharedPubspec]), ['build-ios']);
  });

  test('a package with its own build step builds every platform', () {
    publish('sqlite', '1.0.0');
    write('cache/hosted/pub.dev/sqlite-1.0.0/hook/build.dart', '');
    lock({'path': '1.0.0', 'sqlite': '1.0.0'});

    expect(builds([sharedPubspec]), both);
  });

  test('a platform file builds its platform', () {
    expect(builds(['Flutter/app/ios/Runner/Info.plist']), ['build-ios']);
    write('Flutter/shared/darwin/Sources/a.swift', '');
    expect(builds(['Flutter/shared/darwin/Sources/a.swift']), both);
  });

  test('a changed flutter section or SDK limit builds', () {
    write(sharedPubspec, '${_sharedPubspec}flutter:\n  assets:\n    - a.png\n');
    expect(builds([sharedPubspec]), both);

    write(sharedPubspec, _sharedPubspec);
    write(
      'Flutter/app/pubspec.yaml',
      _appPubspec.replaceFirst('^3.0.0', '^3.2.0'),
    );
    expect(builds(['Flutter/app/pubspec.yaml']), both);
  });

  test('what cannot be told builds', () {
    expect(builds([sharedPubspec]), isEmpty);
    expect(builds([sharedPubspec], unresolved: {'Flutter/app'}), both);

    // A version that pub no longer has may have been a plugin.
    lock({'path': '2.0.0'});
    expect(builds([sharedPubspec]), both);

    lock({'path': '1.0.0'});
    earlier.remove('Flutter/app/pubspec.lock');
    expect(builds([sharedPubspec]), both);
  });
}
