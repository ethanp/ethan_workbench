import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:yaml/yaml.dart';

import '../deploy/deploy_platform.dart';
import 'dart_import_reachability.dart';
import 'workbench_project.dart';
import 'local_path_dependency_closure.dart';

/// Mirrors `deploy.rb` source hashing so change detection matches deploy skips.
abstract final class DeploySourceHasher() {
  /// Not source, or written by pub get and the build itself, which must not
  /// make a deploy look like an edit.
  static const _volatilePathSegments = {
    '.dart_tool',
    '.git',
    '.idea',
    '.symlinks',
    '.vscode',
    'build',
    'ephemeral',
    'node_modules',
    'Pods',
    'RunnerTests',
    'xcuserdata',
  };

  static const _volatileFileNames = {
    '.DS_Store',
    '.gitignore',
    'Flutter.podspec',
    'flutter_export_environment.sh',
    'Generated.xcconfig',
    'GeneratedPluginRegistrant.h',
    'GeneratedPluginRegistrant.m',
    'GeneratedPluginRegistrant.swift',
  };

  static Future<DeploySourceStatus> statusFor({
    required String projectPath,
    required DeployPlatform platform,
    DeploySourceHashMemo? memo,
  }) async {
    final hashFile = File(
      path.join(projectPath, '.deploy_${platform.name}_hash'),
    );
    if (!await hashFile.exists()) {
      return DeploySourceStatus.neverDeployed;
    }
    final lastDeployedHash = (await hashFile.readAsString()).trim();
    final currentHash = await sourceHash(
      projectPath: projectPath,
      platform: platform,
      memo: memo,
    );
    if (currentHash == lastDeployedHash) {
      return DeploySourceStatus.unchanged;
    }
    return DeploySourceStatus.changed;
  }

  static Future<Map<DeployPlatform, DeploySourceStatus>> statusesFor({
    required String projectPath,
    required Iterable<DeployPlatform> platforms,
    DeploySourceHashMemo? memo,
  }) async {
    final statuses = <DeployPlatform, DeploySourceStatus>{};
    for (final platform in platforms) {
      statuses[platform] = await statusFor(
        projectPath: projectPath,
        platform: platform,
        memo: memo,
      );
    }
    return statuses;
  }

  /// Same inputs and ordering as `Deployer#source_hash` in deploy.rb. Covers
  /// each file's path as well as its contents, so a rename counts.
  ///
  /// Of a local dependency, only what can end up in the app counts: Dart files
  /// the app's import graph reaches (see [DartImportReachability]), the rest of
  /// `lib`, its native code for [platform], and what its pubspec bundles.
  static Future<String> sourceHash({
    required String projectPath,
    required DeployPlatform platform,
    DeploySourceHashMemo? memo,
  }) async {
    final sourceFilePaths = await sourceFiles(
      projectPath: projectPath,
      platform: platform,
      memo: memo,
    );
    final hashMemo = memo ?? DeploySourceHashMemo();
    final bytes = BytesBuilder(copy: false);
    for (final filePath in sourceFilePaths) {
      try {
        final Uint8List contents = await hashMemo.bytesFor(filePath);
        final String relativePath = path.relative(
          filePath,
          from: path.normalize(path.absolute(projectPath)),
        );
        bytes
          ..add(utf8.encode('$relativePath\x00'))
          ..add(contents)
          ..addByte(0);
      } on FileSystemException {
        // Deleted between listing and reading (build churn): it no longer
        // contributes to the source hash.
      }
    }
    return md5.convert(bytes.toBytes()).toString();
  }

  /// Absolute paths, sorted, of the files [sourceHash] covers.
  static Future<List<String>> sourceFiles({
    required String projectPath,
    required DeployPlatform platform,
    DeploySourceHashMemo? memo,
  }) async {
    final normalizedProjectPath = path.normalize(path.absolute(projectPath));
    final appSearchRoots = <String>[
      'lib',
      platform.name,
      'pubspec.yaml',
      'pubspec.lock',
      ...await _bundledPaths(normalizedProjectPath),
    ];

    final hashMemo = memo ?? DeploySourceHashMemo();
    final sourceFilePaths = <String>{};
    for (final searchRoot in appSearchRoots) {
      sourceFilePaths.addAll(
        await hashMemo.filesUnder(
          packageRoot: normalizedProjectPath,
          relativeRoot: searchRoot,
        ),
      );
    }

    final localDependencyRoots = await LocalPathDependencyClosure(
      normalizedProjectPath,
    ).resolve();
    final Set<String>? reachableDartFilePaths = await DartImportReachability(
      appPackageRoot: normalizedProjectPath,
      localDependencyRoots: localDependencyRoots,
      hashMemo: hashMemo,
    ).reachableFrom(sourceFilePaths.where(_isDartFile));
    for (final localDependencyRoot in localDependencyRoots) {
      final dependencyFilePaths = <String>[
        for (final String packagePath in [
          'pubspec.yaml',
          'lib',
          platform.name,
          'darwin',
          ...await _bundledPaths(localDependencyRoot),
        ])
          ...await hashMemo.filesUnder(
            packageRoot: localDependencyRoot,
            relativeRoot: packagePath,
          ),
      ];
      sourceFilePaths.addAll(
        dependencyFilePaths.where(
          (filePath) =>
              reachableDartFilePaths == null ||
              !_isDartFile(filePath) ||
              reachableDartFilePaths.contains(filePath),
        ),
      );
    }
    return sourceFilePaths.toList()..sort();
  }

  static bool _isDartFile(String filePath) => filePath.endsWith('.dart');

  /// The files a package's pubspec puts in the app: assets, shaders and fonts.
  /// A `packages/...` entry is in that package's `lib`, which counts whole.
  static Future<List<String>> _bundledPaths(String packageRoot) async {
    final pubspecFile = File(path.join(packageRoot, 'pubspec.yaml'));
    if (!await pubspecFile.exists()) return const [];
    final Object? pubspec = loadYaml(await pubspecFile.readAsString());
    final Object? flutterSection = pubspec is YamlMap
        ? pubspec['flutter']
        : null;
    if (flutterSection is! YamlMap) return const [];
    return [
          for (final String sectionName in const ['assets', 'shaders'])
            for (final Object? entry in _entriesOf(flutterSection[sectionName]))
              entry is YamlMap ? entry['path'] : entry,
          for (final Object? family in _entriesOf(flutterSection['fonts']))
            if (family is YamlMap)
              for (final Object? font in _entriesOf(family['fonts']))
                if (font is YamlMap) font['asset'],
        ]
        .whereType<String>()
        .where((entry) => !entry.startsWith('packages/'))
        .toList();
  }

  static Iterable<Object?> _entriesOf(Object? yamlList) =>
      yamlList is YamlList ? yamlList : const [];

  static bool isVolatileRelativePath(String relativePath) =>
      _volatileFileNames.contains(path.basename(relativePath)) ||
      path.split(relativePath).any(_volatilePathSegments.contains);
}

/// Reuses file lists and bytes across one evaluate-changes pass.
class DeploySourceHashMemo() {
  final Map<String, List<String>> _filesByRoot = {};
  final Map<String, Uint8List> _bytesByFile = {};
  final Map<String, List<String>> directiveUrisByFile = {};

  Future<Uint8List> bytesFor(String filePath) async {
    final cachedBytes = _bytesByFile[filePath];
    if (cachedBytes != null) return cachedBytes;
    final fileBytes = await File(filePath).readAsBytes();
    _bytesByFile[filePath] = fileBytes;
    return fileBytes;
  }

  Future<List<String>> filesUnder({
    required String packageRoot,
    required String relativeRoot,
  }) async {
    final cacheKey = '$packageRoot::$relativeRoot';
    final cachedPaths = _filesByRoot[cacheKey];
    if (cachedPaths != null) return cachedPaths;
    final listedPaths = await _listFilesUnder(
      packageRoot: packageRoot,
      relativeRoot: relativeRoot,
    );
    _filesByRoot[cacheKey] = listedPaths;
    return listedPaths;
  }

  static Future<List<String>> _listFilesUnder({
    required String packageRoot,
    required String relativeRoot,
  }) async {
    final absoluteRoot = path.normalize(path.join(packageRoot, relativeRoot));
    final entityType = await FileSystemEntity.type(absoluteRoot);
    if (entityType == FileSystemEntityType.notFound) return const [];
    if (entityType == FileSystemEntityType.file) {
      return DeploySourceHasher.isVolatileRelativePath(relativeRoot)
          ? const []
          : [absoluteRoot];
    }

    final sourceFilePaths = <String>[];
    await for (final entity in Directory(
      absoluteRoot,
    ).list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final relativePath = path.relative(entity.path, from: packageRoot);
      if (DeploySourceHasher.isVolatileRelativePath(relativePath)) continue;
      sourceFilePaths.add(path.normalize(entity.path));
    }
    return sourceFilePaths;
  }
}
