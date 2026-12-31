import 'package:path/path.dart' as path;

enum TrainCheckKind({required final String key}) {
  analyze(key: 'analyze'),
  test(key: 'test'),
  smoke(key: 'smoke'),
  node(key: 'node'),
  buildMacos(key: 'build-macos'),
  buildIos(key: 'build-ios');

  bool get isBuild => this == buildMacos || this == buildIos;

  /// Whether it runs test files, which can be run again a few at a time.
  bool get runsTestFiles => this == test || this == smoke || this == node;

  static TrainCheckKind fromKey(String key) =>
      values.firstWhere((kind) => kind.key == key);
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

  /// A whole check and a run of a few of its files are one.
  String get wholeKey => '${kind.key} $folder';

  /// What the timing script calls the project, or the train the node folder.
  String get testTimesProject =>
      kind == TrainCheckKind.node ? folder : path.basename(folder);
}
