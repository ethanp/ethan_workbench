import 'package:path/path.dart' as path;

import '../version_skew/known_names.dart';

enum TrainCheckKind({
  required final String key,

  /// What a check of this kind is labelled and timed as, before its folder.
  required final String said,
}) {
  analyze(key: 'analyze', said: 'flutter analyze'),
  test(key: 'test', said: 'flutter test'),
  smoke(key: 'smoke', said: 'smoke test'),
  node(key: 'node', said: 'node --test'),
  buildMacos(key: 'build-macos', said: 'flutter build macos'),
  buildIos(key: 'build-ios', said: 'flutter build ios');

  bool get isBuild => this == buildMacos || this == buildIos;

  /// Whether it runs test files, which can be run again a few at a time.
  bool get runsTestFiles => this == test || this == smoke || this == node;

  /// Whether the step [label] in `timings.jsonl` ran test files.
  static bool isTestRunStep(String label) => values.any(
    (kind) => kind.runsTestFiles && label.startsWith('${kind.said} in '),
  );

  /// Throws [UnknownName] for a check of another version: a train must not run
  /// without it as if it had passed.
  static TrainCheckKind fromKey(String key) => values.firstWhere(
    (kind) => kind.key == key,
    orElse: () => throw UnknownName(TrainCheckKind, key),
  );
}

/// One thing the release train runs on the code it stacked: what the queue and
/// the train under way record of it, and the runner runs.
class const TrainCheck({
  required final TrainCheckKind kind,

  /// The package, or folder of node tests, by its path under the code root.
  required final String folder,
  required final String label,

  /// The packages it reads, taken ones first; null for node tests, whose
  /// scripts import across their whole repo.
  final List<String>? needs,

  /// Set on a run of just these test files, and on what the train under way
  /// records, for each of its test files.
  final List<String>? files,
}) {
  factory fromJson(Map<String, dynamic> json) => TrainCheck(
    kind: TrainCheckKind.fromKey(json['kind'] as String),
    folder: json['folder'] as String,
    label: json['label'] as String,
    files: (json['files'] as List<dynamic>?)?.cast<String>(),
  );

  Map<String, Object> toJson() => {
    'kind': kind.key,
    'folder': folder,
    'label': label,
    'files': ?files,
  };

  /// This check narrowed to [files], or itself without any.
  TrainCheck onlyFiles(List<String> files) => files.isEmpty
      ? this
      : TrainCheck(
          kind: kind,
          folder: folder,
          label: '$label: ${files.join(' ')}',
          needs: needs,
          files: files,
        );

  TrainCheck withFiles(List<String> files) => TrainCheck(
    kind: kind,
    folder: folder,
    label: label,
    needs: needs,
    files: files,
  );

  /// `Workbench tests failed`, for whoever sent the change.
  String get failureCaption {
    final String package = path.basename(folder).replaceAll('_', ' ');
    final String what = switch (kind) {
      TrainCheckKind.analyze => 'analysis',
      TrainCheckKind.test || TrainCheckKind.node => 'tests',
      TrainCheckKind.smoke => 'smoke test',
      TrainCheckKind.buildMacos => 'Mac build',
      TrainCheckKind.buildIos => 'iPhone build',
    };
    return '${package[0].toUpperCase()}${package.substring(1)} $what failed';
  }

  /// A whole check and a run of a few of its files are one.
  String get wholeKey => '${kind.key} $folder';

  /// What the timing script calls the project, or the train the node folder.
  String get testTimesProject =>
      kind == TrainCheckKind.node ? folder : path.basename(folder);
}
