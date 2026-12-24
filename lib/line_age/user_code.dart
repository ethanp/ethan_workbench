import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as path;
import 'package:yaml/yaml.dart';

import 'source_language.dart';

/// Which of a repo's files Line age counts, and what each is for.
///
/// Read from the repo's own `line_age.yaml`, which lists the paths behind each
/// domain of the app. The same list decides both, so a file can never have a
/// domain and not be counted. A file belongs to the first domain that lists it.
class UserCode._(
  final String _gitRoot,
  final List<_DomainPath> _domainPaths, {

  /// False for a repo with no `line_age.yaml`: all its code counts, grouped by
  /// directory.
  required final bool namesDomains,
}) {
  static const configFileName = 'line_age.yaml';

  static const _generatedSuffixes = [
    '.g.dart',
    '.freezed.dart',
    '.gr.dart',
    '.gen.dart',
    '.mocks.dart',
  ];

  /// Other people's code, for a repo that commits it. `build` is not here:
  /// git ignores the output folder, and `lib/build` can be the app's own.
  static const _dependencyFolders = {'.symlinks', 'Pods', 'node_modules'};

  static const _flutterPlatformFolders = {
    'android',
    'ios',
    'linux',
    'macos',
    'web',
    'windows',
  };

  static const _toolConfigFiles = {
    configFileName,
    'analysis_options.yaml',
    'devtools_options.yaml',
    'pubspec.yaml',
  };

  final Map<String, String?> _domainByPath = {};

  /// Throws a [FormatException] saying what is wrong when `line_age.yaml`
  /// does not have the expected shape.
  factory of(String gitRoot) {
    final configFile = File(path.join(gitRoot, configFileName));
    if (!configFile.existsSync()) {
      return UserCode._(gitRoot, [
        _DomainPath(domain: 'Code', pattern: '.'),
      ], namesDomains: false);
    }
    return UserCode._(
      gitRoot,
      _domainPathsIn(configFile.readAsStringSync()),
      namesDomains: true,
    );
  }

  static List<_DomainPath> _domainPathsIn(String yaml) {
    final Object? document;
    try {
      document = loadYaml(yaml);
    } on YamlException catch (error) {
      throw FormatException('$configFileName: ${error.message}');
    }
    final Object? domains = document is YamlMap ? document['user_code'] : null;
    if (domains is! YamlMap || domains.isEmpty) {
      throw const FormatException(
        '$configFileName needs a user_code map of domain names to paths.',
      );
    }
    return [
      for (final MapEntry(key: domain, value: paths) in domains.entries)
        for (final pattern in paths is YamlList ? paths : [paths])
          if (pattern is String && pattern.trim().isNotEmpty)
            _DomainPath(domain: '$domain', pattern: pattern.trim())
          else
            throw FormatException(
              '$configFileName: "$domain" needs a path or a list of paths.',
            ),
    ];
  }

  /// Changes exactly when a different set of files could count. Moving a path
  /// to another domain leaves it alone.
  String get countingFingerprint => [
    ..._domainPaths.map((domainPath) => domainPath.pattern).toSet().toList()
      ..sort(),
    '$namesDomains',
    ...SourceLanguage.values.map((language) => language.name),
  ].join('\n');

  /// Null when the file does not count.
  String? domainOf(String relativePath) =>
      _domainByPath.putIfAbsent(relativePath, () => _firstDomain(relativePath));

  String? _firstDomain(String relativePath) {
    if (_generatedSuffixes.any(relativePath.endsWith)) return null;
    if (_toolConfigFiles.contains(path.posix.basename(relativePath))) {
      return null;
    }
    final folders = path.posix.split(path.posix.dirname(relativePath));
    if (folders.any(_dependencyFolders.contains)) return null;
    if (!namesDomains && _isFlutterPlatformRunner(folders)) return null;
    for (final domainPath in _domainPaths) {
      if (domainPath.counts(relativePath)) return domainPath.domain;
    }
    return null;
  }

  /// Flutter's generated platform folders. A repo with code of its own in
  /// there lists it in `line_age.yaml`.
  bool _isFlutterPlatformRunner(List<String> folders) => folders.indexed.any(
    (folder) =>
        _flutterPlatformFolders.contains(folder.$2) &&
        File(
          path.joinAll([_gitRoot, ...folders.take(folder.$1), 'pubspec.yaml']),
        ).existsSync(),
  );
}

/// One path listed under a domain: a folder, a file, or a glob for either.
class _DomainPath({
  required final String domain,
  required final String pattern,
}) {
  late final Glob _itself = Glob(pattern, context: path.posix);
  late final Glob _insideIt = Glob(
    pattern == '.' ? '**' : '$pattern/**',
    context: path.posix,
  );

  /// `scripts/deploy` and `rules/**.md` say which kind of file they mean, so
  /// they count it whatever it is. `lib` and `lib/**/*goal*` do not, so they
  /// count only code.
  late final bool _namesFileType =
      !path.posix.basename(pattern).contains('*') ||
      path.posix.extension(pattern).length > 1 &&
          !path.posix.extension(pattern).contains('*');

  bool counts(String relativePath) {
    if (_namesFileType && _itself.matches(relativePath)) return true;
    if (!(SourceLanguage.of(relativePath)?.isCode ?? false)) return false;
    return _itself.matches(relativePath) || _insideIt.matches(relativePath);
  }
}
