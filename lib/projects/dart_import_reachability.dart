import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import 'deploy_source_hasher.dart';

/// Finds the Dart files of local path packages that an app can actually
/// compile, by following `import` / `export` / `part` directives from the
/// app's own sources.
///
/// Mirrors `DartImportReachability` in deploy.rb: both must pick the same
/// files or the deploy skip check and the Workbench "Changed" status disagree.
class DartImportReachability({
  required final String appPackageRoot,
  required final List<String> localDependencyRoots,
  required final DeploySourceHashMemo hashMemo,
}) {
  static final RegExp _directive = RegExp(
    r'''^\s*(?:import|export|part)\s+r?['"]([^'"]+)['"]([^;]*);''',
    multiLine: true,
  );
  static final RegExp _conditionalUri = RegExp(
    r'''\bif\s*\([^)]*\)\s*['"]([^'"]+)['"]''',
  );

  /// Absolute paths of every Dart file reachable from [entryFilePaths].
  ///
  /// Only files inside the app or its local dependencies are followed:
  /// hosted packages and the SDK cannot import local packages. Both branches
  /// of a conditional import count as reachable. Returns null when the app has
  /// no `.dart_tool/package_config.json` (never ran `pub get`), so callers
  /// fall back to treating every Dart file as reachable.
  Future<Set<String>?> reachableFrom(Iterable<String> entryFilePaths) async {
    final Map<String, String>? libraryDirectoryByPackageName =
        await _libraryDirectoryByPackageName();
    if (libraryDirectoryByPackageName == null) return null;

    final List<String> followableRoots = [
      appPackageRoot,
      ...localDependencyRoots,
    ];
    final Set<String> reachableFilePaths = {};
    final List<String> pendingFilePaths = entryFilePaths.toList();
    while (pendingFilePaths.isNotEmpty) {
      final String filePath = pendingFilePaths.removeLast();
      if (!reachableFilePaths.add(filePath)) continue;
      for (final String directiveUri in await _directiveUrisIn(filePath)) {
        final String? importedFilePath = _resolve(
          directiveUri,
          importingFilePath: filePath,
          libraryDirectoryByPackageName: libraryDirectoryByPackageName,
        );
        if (importedFilePath == null) continue;
        if (!followableRoots.any(
          (root) => path.isWithin(root, importedFilePath),
        )) {
          continue;
        }
        pendingFilePaths.add(importedFilePath);
      }
    }
    return reachableFilePaths;
  }

  Future<List<String>> _directiveUrisIn(String filePath) async {
    final List<String>? cachedUris = hashMemo.directiveUrisByFile[filePath];
    if (cachedUris != null) return cachedUris;
    final List<String> directiveUris = [];
    try {
      final String source = utf8.decode(
        await hashMemo.bytesFor(filePath),
        allowMalformed: true,
      );
      for (final RegExpMatch directive in _directive.allMatches(source)) {
        directiveUris.add(directive.group(1)!);
        for (final RegExpMatch conditional in _conditionalUri.allMatches(
          directive.group(2)!,
        )) {
          directiveUris.add(conditional.group(1)!);
        }
      }
    } on FileSystemException {
      // Imported file does not exist (generated file not built yet).
    }
    hashMemo.directiveUrisByFile[filePath] = directiveUris;
    return directiveUris;
  }

  String? _resolve(
    String directiveUri, {
    required String importingFilePath,
    required Map<String, String> libraryDirectoryByPackageName,
  }) {
    final Uri uri = Uri.parse(directiveUri);
    if (uri.scheme == 'dart') return null;
    if (uri.scheme == 'package') {
      final String packageName = uri.pathSegments.first;
      final String? libraryDirectory =
          libraryDirectoryByPackageName[packageName];
      if (libraryDirectory == null) return null;
      return path.normalize(
        path.joinAll([libraryDirectory, ...uri.pathSegments.skip(1)]),
      );
    }
    if (uri.scheme.isNotEmpty) return null;
    return path.normalize(
      path.join(path.dirname(importingFilePath), uri.toFilePath()),
    );
  }

  Future<Map<String, String>?> _libraryDirectoryByPackageName() async {
    final File packageConfigFile = File(
      path.join(appPackageRoot, '.dart_tool', 'package_config.json'),
    );
    if (!await packageConfigFile.exists()) return null;
    final Uri packageConfigDirectoryUri = Directory(
      path.dirname(packageConfigFile.path),
    ).uri;
    final Object? packageConfig = jsonDecode(
      await packageConfigFile.readAsString(),
    );
    final Map<String, String> libraryDirectoryByPackageName = {};
    for (final Object? package
        in (packageConfig! as Map<String, Object?>)['packages']!
            as List<Object?>) {
      final Map<String, Object?> packageEntry =
          package! as Map<String, Object?>;
      final String packageRoot = path.normalize(
        packageConfigDirectoryUri
            .resolve(packageEntry['rootUri']! as String)
            .toFilePath(),
      );
      libraryDirectoryByPackageName[packageEntry['name']! as String] = path
          .normalize(
            path.join(packageRoot, packageEntry['packageUri'] as String? ?? ''),
          );
    }
    return libraryDirectoryByPackageName;
  }
}
