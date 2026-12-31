import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:path/path.dart' as path;
import 'package:yaml/yaml.dart';

/// What is known of the code as it was before a change, to compare with what
/// the change made of it.
class BeforeChange({
  /// The committed text of a file, by its path under the code root, or null
  /// when it was not there.
  required final String? Function(String file) textOf,

  /// App folders whose dependencies could not be resolved, so that their lock
  /// files say nothing of the change.
  final Set<String> unresolvedApps = const {},

  /// Where pub keeps the packages of the versions locked before.
  String? pubCache,
}) {
  final String pubCache =
      pubCache ??
      Platform.environment['PUB_CACHE'] ??
      path.join(Platform.environment['HOME']!, '.pub-cache');
}

/// Whether a change reaches what goes into one app's native build: its platform
/// files, the packages with native code or a build step, and the build
/// settings of its pubspecs. Where that cannot be told, it does.
class const NativeBuildChanges({
  required final String root,
  required final String appFolder,

  /// The changed files of the app and of the packages it takes by path, each
  /// with the folder of its package.
  required final Map<String, String> changed,

  /// Null when nothing is known of the code before, which leaves dependencies
  /// and build settings untold.
  final BeforeChange? before,
}) {
  /// Whether the dependencies the app resolves to may have changed.
  static bool mayChangeDependencies(Iterable<String> files) => files.any(
    (file) =>
        const ['pubspec.yaml', 'pubspec.lock'].contains(path.basename(file)),
  );

  bool reaches(String platform) =>
      _changesPlatformFiles(platform) ||
      _changesBuildSettings() ||
      _changesNativePackages(platform);

  bool _changesPlatformFiles(String platform) => changed.entries.any((entry) {
    final List<String> inPackage = path.split(
      path.relative(entry.key, from: entry.value),
    );
    if (inPackage.contains(platform) || inPackage.contains('darwin')) {
      return true;
    }
    // The sources a plugin or a build step compiles from.
    return const ['hook', 'src'].contains(inPackage.first) &&
        _isNative(path.join(root, entry.value), platform);
  });

  /// The `flutter:` section or the SDK limits of a changed pubspec.yaml.
  bool _changesBuildSettings() => changed.keys
      .where((file) => path.basename(file) == 'pubspec.yaml')
      .any((file) {
        final Map<dynamic, dynamic>? earlier = _yamlMap(before?.textOf(file));
        final Map<dynamic, dynamic>? now = _yamlMap(_textNow(file));
        if (earlier == null || now == null) return true;
        return const ['flutter', 'environment'].any(
          (section) => !const DeepCollectionEquality().equals(
            earlier[section],
            now[section],
          ),
        );
      });

  /// Whether a plugin, or a package with its own build step, was added, removed
  /// or changed version.
  bool _changesNativePackages(String platform) {
    if (!mayChangeDependencies(changed.keys)) return false;
    final BeforeChange? earlier = before;
    if (earlier == null || earlier.unresolvedApps.contains(appFolder)) {
      return true;
    }
    final String lockFile = path.join(appFolder, 'pubspec.lock');
    final Map<dynamic, dynamic>? lockedBefore = _lockedPackages(
      earlier.textOf(lockFile),
    );
    final Map<dynamic, dynamic>? lockedNow = _lockedPackages(
      _textNow(lockFile),
    );
    if (lockedBefore == null || lockedNow == null) return true;
    final Map<String, String> foldersNow = _resolvedFolders();
    for (final name in {...lockedBefore.keys, ...lockedNow.keys}) {
      final Map<dynamic, dynamic>? was = lockedBefore[name] as Map?;
      final Map<dynamic, dynamic>? isNow = lockedNow[name] as Map?;
      // Whether it is taken directly does not change what is built.
      if (const DeepCollectionEquality().equals(
        [was?['source'], was?['version'], was?['description']],
        [isNow?['source'], isNow?['version'], isNow?['description']],
      )) {
        continue;
      }
      if (was != null &&
          _isNative(
            _folderBefore('$name', was, earlier.pubCache, foldersNow),
            platform,
          )) {
        return true;
      }
      if (isNow != null && _isNative(foldersNow['$name'], platform)) {
        return true;
      }
    }
    return false;
  }

  /// Where the package locked as [locked] is on disk, or null when unknown.
  String? _folderBefore(
    String name,
    Map<dynamic, dynamic> locked,
    String pubCache,
    Map<String, String> foldersNow,
  ) {
    final Object? description = locked['description'];
    return switch (locked['source']) {
      'hosted' when description is Map => path.join(
        pubCache,
        'hosted',
        Uri.parse('${description['url']}').host,
        '$name-${locked['version']}',
      ),
      'path' when description is Map => path.join(
        root,
        appFolder,
        '${description['path']}',
      ),
      // The same SDK builds both.
      'sdk' => foldersNow[name],
      _ => null,
    };
  }

  /// Each package the app resolved to, by name, with its folder.
  Map<String, String> _resolvedFolders() {
    final String toolFolder = path.join(root, appFolder, '.dart_tool');
    final config = File(path.join(toolFolder, 'package_config.json'));
    if (!config.existsSync()) return const {};
    final Map<String, dynamic> json =
        jsonDecode(config.readAsStringSync()) as Map<String, dynamic>;
    return {
      for (final package
          in (json['packages'] as List<dynamic>).cast<Map<String, dynamic>>())
        package['name'] as String: path.normalize(
          path.join(
            toolFolder,
            Uri.parse(package['rootUri'] as String).toFilePath(),
          ),
        ),
    };
  }

  /// Whether the package in [folder] is a plugin on [platform] or has a build
  /// step of its own. A package that cannot be read may be either.
  bool _isNative(String? folder, String platform) {
    if (folder == null) return true;
    final pubspec = File(path.join(folder, 'pubspec.yaml'));
    if (!pubspec.existsSync()) return true;
    if ([
      'build.dart',
      'link.dart',
    ].any((hook) => File(path.join(folder, 'hook', hook)).existsSync())) {
      return true;
    }
    final Map<dynamic, dynamic>? manifest = _yamlMap(
      pubspec.readAsStringSync(),
    );
    if (manifest == null) return true;
    final Object? flutter = manifest['flutter'];
    final Object? plugin = flutter is Map ? flutter['plugin'] : null;
    if (plugin == null) return false;
    final Object? platforms = plugin is Map ? plugin['platforms'] : null;
    // The older format names no platforms.
    return platforms is! Map || platforms.containsKey(platform);
  }

  String? _textNow(String file) {
    final onDisk = File(path.join(root, file));
    return onDisk.existsSync() ? onDisk.readAsStringSync() : null;
  }

  static Map<dynamic, dynamic>? _yamlMap(String? text) {
    if (text == null) return null;
    try {
      final Object? document = loadYaml(text);
      return document is Map ? document : null;
    } on YamlException {
      return null;
    }
  }

  static Map<dynamic, dynamic>? _lockedPackages(String? lockText) {
    final Object? packages = _yamlMap(lockText)?['packages'];
    return packages is Map ? packages : null;
  }
}
