import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/projects/deploy_source_hasher.dart';
import 'package:workbench/projects/local_path_dependency_closure.dart';
import 'package:workbench/tooling/homebrew_ruby.dart';

void main() {
  late _DeployHashFixture fixture;

  setUp(() {
    fixture = _DeployHashFixture.create();
  });

  tearDown(() {
    fixture.delete();
  });

  test('what a check remembers follows every later write', () async {
    final memory = UnchangedSourceMemory();
    Future<String> rememberingHash() => DeploySourceHasher.sourceHash(
      projectPath: fixture.appDirectory.path,
      platform: DeployPlatform.macos,
      memo: DeploySourceHashMemo(unchangedSources: memory),
    );
    // Only files that have been left alone for a while are remembered.
    await Future<void>.delayed(const Duration(seconds: 4));
    final String originalHash = await rememberingHash();
    expect(await rememberingHash(), originalHash);

    // The same length as before, so only the file's times tell them apart.
    fixture.writeDirectSource(
      fixture.directSource.replaceFirst('direct\n', 'DIRECT\n'),
    );
    final String editedHash = await rememberingHash();
    expect(editedHash, isNot(originalHash));
    expect(editedHash, await fixture.dartHash());

    // A new import reaches a file the hash did not cover.
    fixture.writeDirectSource("import 'unimported.dart';\n");
    final String importingHash = await rememberingHash();
    expect(importingHash, await fixture.dartHash());

    fixture.writeAppFile('lib/added.dart', 'added\n');
    expect(await rememberingHash(), isNot(importingHash));
  });

  test('direct local dependency source changes the hash', () async {
    final String originalHash = await fixture.dartHash();

    fixture.writeDirectSource('direct changed\n');

    expect(await fixture.dartHash(), isNot(originalHash));
  });

  test('transitive local dependency source changes the hash', () async {
    final String originalHash = await fixture.dartHash();

    fixture.writeTransitiveSource('transitive changed\n');

    expect(await fixture.dartHash(), isNot(originalHash));
  });

  test('unrelated sibling package does not change the hash', () async {
    final String originalHash = await fixture.dartHash();

    fixture.writeUnrelatedSource('unrelated changed\n');

    expect(await fixture.dartHash(), originalHash);
  });

  test('local dev dependency source does not change deploy hash', () async {
    final String originalHash = await fixture.dartHash();

    fixture.writeDevToolSource('dev tool changed\n');

    expect(await fixture.dartHash(), originalHash);
  });

  test('unimported library file does not change the hash', () async {
    final String originalHash = await fixture.dartHash();

    fixture.writeUnimportedDirectSource('unimported changed\n');

    expect(await fixture.dartHash(), originalHash);
  });

  test('library test file does not change the hash', () async {
    final String originalHash = await fixture.dartHash();

    fixture.writeDirectTest('test changed\n');

    expect(await fixture.dartHash(), originalHash);
  });

  test('conditionally imported library file changes the hash', () async {
    final String originalHash = await fixture.dartHash();

    fixture.writeConditionalDirectSource('conditional changed\n');

    expect(await fixture.dartHash(), isNot(originalHash));
  });

  test('library asset still changes the hash', () async {
    final String originalHash = await fixture.dartHash();

    fixture.writeDirectAsset('asset changed\n');

    expect(await fixture.dartHash(), isNot(originalHash));
  });

  test('without package_config every library file counts', () async {
    File(
      path.join(fixture.appDirectory.path, '.dart_tool', 'package_config.json'),
    ).deleteSync();
    final String originalHash = await fixture.dartHash();

    fixture.writeUnimportedDirectSource('unimported changed\n');

    expect(await fixture.dartHash(), isNot(originalHash));
    expect(await fixture.dartHash(), await fixture.rubyHash());
  });

  test('dependency cycles terminate with each package included once', () async {
    final localPackageRoots = await LocalPathDependencyClosure(
      fixture.appDirectory.path,
    ).resolve();

    expect(
      localPackageRoots,
      [
        fixture.directPackageDirectory.path,
        fixture.transitivePackageDirectory.path,
      ]..sort(),
    );
    expect(await fixture.dartHash(), isNotEmpty);
  });

  for (final (what, changedPath) in const [
    ('a bundled asset', 'assets/icons/star.svg'),
    ('a font', 'assets/Sample.ttf'),
    ('the bundled .env', '.env'),
    ('the Xcode project', 'macos/Runner.xcodeproj/project.pbxproj'),
    ('a second target such as a Watch app', 'macos/Sample Watch App/App.swift'),
    ("a library's bundled asset", '../packages/direct/shaders/glow.frag'),
    ("a library's native code", '../packages/direct/macos/Plugin.swift'),
  ]) {
    test('$what changes the hash, the same in Dart and deploy.rb', () async {
      final String originalHash = await fixture.dartHash();
      fixture.writeAppFile(changedPath, 'edited\n');
      final String editedHash = await fixture.dartHash();
      expect(editedHash, isNot(originalHash));
      expect(await fixture.rubyHash(), editedHash);
    });
  }

  test('a renamed asset changes the hash', () async {
    final String originalHash = await fixture.dartHash();
    File(
      path.join(fixture.appDirectory.path, 'assets/icons/star.svg'),
    ).renameSync(path.join(fixture.appDirectory.path, 'assets/icons/moon.svg'));
    expect(await fixture.dartHash(), isNot(originalHash));
  });

  for (final ignoredPath in const [
    '../packages/direct/README.md',
    '../packages/direct/example/notes.txt',
    'README.md',
    'assets/not_bundled.txt',
    'macos/Flutter/ephemeral/Flutter-Generated.xcconfig',
    'macos/Flutter/GeneratedPluginRegistrant.swift',
    'macos/Runner.xcodeproj/xcuserdata/me/state.plist',
    'macos/RunnerTests/RunnerTests.swift',
  ]) {
    test('$ignoredPath does not change the hash', () async {
      final String originalHash = await fixture.dartHash();
      fixture.writeAppFile(ignoredPath, 'edited\n');
      expect(await fixture.dartHash(), originalHash);
      expect(await fixture.rubyHash(), originalHash);
    });
  }

  test('Dart source hash matches deploy.rb source hash mode', () async {
    expect(await fixture.dartHash(), await fixture.rubyHash());
  });
}

class _DeployHashFixture(final Directory fixtureDirectory) {
  static _DeployHashFixture create() {
    final fixtureDirectory = Directory.systemTemp.createTempSync(
      'workbench_hash_',
    );
    final fixture = _DeployHashFixture(fixtureDirectory);
    fixture._writeInitialTree();
    return fixture;
  }

  Directory get appDirectory =>
      Directory(path.join(fixtureDirectory.path, 'app'));

  Directory get directPackageDirectory =>
      Directory(path.join(fixtureDirectory.path, 'packages', 'direct'));

  Directory get transitivePackageDirectory =>
      Directory(path.join(fixtureDirectory.path, 'packages', 'transitive'));

  Directory get _unrelatedPackageDirectory =>
      Directory(path.join(fixtureDirectory.path, 'packages', 'unrelated'));

  Directory get _devToolPackageDirectory =>
      Directory(path.join(fixtureDirectory.path, 'packages', 'dev_tool'));

  Future<String> dartHash() => DeploySourceHasher.sourceHash(
    projectPath: appDirectory.path,
    platform: DeployPlatform.macos,
  );

  Future<String> rubyHash() async {
    final deployRubyFile = File(path.join(Directory.current.path, 'deploy.rb'));
    expect(deployRubyFile.existsSync(), isTrue);
    final rubyProcess = await Process.run(HomebrewRuby.executable, [
      deployRubyFile.path,
      'macos',
      '--print-source-hash',
    ], workingDirectory: appDirectory.path);
    expect(rubyProcess.exitCode, 0, reason: rubyProcess.stderr);
    return (rubyProcess.stdout as String).trim();
  }

  /// [relativePath] starts at the app and may lead out of it.
  void writeAppFile(String relativePath, String contents) =>
      _writeFile(appDirectory, relativePath, contents);

  String get directSource =>
      File(path.join(directPackageDirectory.path, 'lib', 'direct.dart'))
          .readAsStringSync();

  void writeDirectSource(String contents) {
    _writeFile(directPackageDirectory, 'lib/direct.dart', contents);
  }

  void writeUnimportedDirectSource(String contents) {
    _writeFile(directPackageDirectory, 'lib/unimported.dart', contents);
  }

  void writeConditionalDirectSource(String contents) {
    _writeFile(directPackageDirectory, 'lib/io_variant.dart', contents);
  }

  void writeDirectTest(String contents) {
    _writeFile(directPackageDirectory, 'test/direct_test.dart', contents);
  }

  void writeDirectAsset(String contents) {
    _writeFile(directPackageDirectory, 'lib/assets/greeting.txt', contents);
  }

  void writeTransitiveSource(String contents) {
    _writeFile(transitivePackageDirectory, 'lib/transitive.dart', contents);
  }

  void writeUnrelatedSource(String contents) {
    _writeFile(_unrelatedPackageDirectory, 'lib/unrelated.dart', contents);
  }

  void writeDevToolSource(String contents) {
    _writeFile(_devToolPackageDirectory, 'lib/dev_tool.dart', contents);
  }

  void delete() => fixtureDirectory.deleteSync(recursive: true);

  void _writeInitialTree() {
    _writeFile(appDirectory, 'pubspec.yaml', '''
name: sample
dependencies:
  direct:
    path: ../packages/direct
dev_dependencies:
  dev_tool:
    path: ../packages/dev_tool
flutter:
  assets:
    - .env
    - path: assets/icons/
    - packages/direct/assets/greeting.txt
  fonts:
    - family: Sample
      fonts:
        - asset: assets/Sample.ttf
''');
    writeAppFile('.env', 'TOKEN=1\n');
    writeAppFile('assets/icons/star.svg', 'star\n');
    writeAppFile('assets/Sample.ttf', 'font\n');
    _writeFile(appDirectory, 'pubspec.lock', 'lock\n');
    _writeFile(
      appDirectory,
      'lib/main.dart',
      "import 'package:direct/direct.dart';\nvoid main() {}\n",
    );
    _writeFile(
      appDirectory,
      '.dart_tool/package_config.json',
      _packageConfig(),
    );
    _writeFile(appDirectory, 'macos/Runner/App.swift', 'struct App {}\n');
    _writeFile(
      appDirectory,
      'lib/.dart_tool/noise.txt',
      'volatile app noise\n',
    );
    _writeFile(directPackageDirectory, 'pubspec.yaml', '''
name: direct
dependencies:
  transitive:
    path: ../transitive
flutter:
  shaders:
    - shaders/glow.frag
''');
    _writeFile(directPackageDirectory, 'shaders/glow.frag', 'glow\n');
    writeDirectSource(
      "import 'web_variant.dart' if (dart.library.io) 'io_variant.dart';\n"
      "import 'package:transitive/transitive.dart';\n"
      'direct\n',
    );
    _writeFile(directPackageDirectory, 'lib/web_variant.dart', 'web\n');
    writeConditionalDirectSource('io\n');
    writeUnimportedDirectSource('unimported\n');
    writeDirectTest('test\n');
    writeDirectAsset('asset\n');
    _writeFile(
      directPackageDirectory,
      '.dart_tool/noise.txt',
      'volatile dependency noise\n',
    );
    _writeFile(transitivePackageDirectory, 'pubspec.yaml', '''
name: transitive
dependencies:
  direct:
    path: ../direct
''');
    writeTransitiveSource('transitive\n');
    _writeFile(_unrelatedPackageDirectory, 'pubspec.yaml', 'name: unrelated\n');
    writeUnrelatedSource('unrelated\n');
    _writeFile(_devToolPackageDirectory, 'pubspec.yaml', 'name: dev_tool\n');
    writeDevToolSource('dev tool\n');
  }

  String _packageConfig() => jsonEncode({
    'configVersion': 2,
    'packages': [
      for (final String name in ['direct', 'transitive'])
        {'name': name, 'rootUri': '../../packages/$name', 'packageUri': 'lib/'},
      {'name': 'sample', 'rootUri': '../', 'packageUri': 'lib/'},
    ],
  });

  void _writeFile(
    Directory packageDirectory,
    String relativePath,
    String contents,
  ) {
    final file = File(path.join(packageDirectory.path, relativePath));
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(contents);
  }
}
