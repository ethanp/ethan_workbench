import '../version_skew/known_names.dart';

/// How a test run ended that did not end itself.
enum TestRunDeath({required final String label}) {
  /// Whoever read what it printed stopped reading, as `| head` does.
  outputCut(label: 'output cut off, as by head'),

  /// Its runner was gone without a word: killed, or crashed.
  runnerGone(label: 'runner killed or crashed'),

  /// A newer Workbench's.
  unknown(label: 'died, in a way this version does not know'),
}

/// The temp folder of one test run going on.
class const OngoingTestTempFolder({
  required final String project,
  required final DateTime startedAt,
  required final int bytes,
  final bool isForTrain = false,

  /// The first 8 characters of each of its session's feedback ids.
  final List<String> feedbackIds = const [],
}) {
  factory fromJson(Map<String, dynamic> json) => OngoingTestTempFolder(
    project: json['project'] as String,
    startedAt: DateTime.fromMillisecondsSinceEpoch(json['startedAt'] as int),
    bytes: json['bytes'] as int,
    isForTrain: json['isForTrain'] as bool,
    feedbackIds: (json['feedbackIds'] as List<dynamic>).cast<String>(),
  );

  Map<String, dynamic> toJson() => {
    'project': project,
    'startedAt': startedAt.millisecondsSinceEpoch,
    'bytes': bytes,
    'isForTrain': isForTrain,
    'feedbackIds': feedbackIds,
  };
}

/// A test run that died, and the temp files it left, removed since.
class const DeadTestRun({
  required final String project,
  required final DateTime startedAt,
  required final int bytes,
  required final TestRunDeath death,
}) {
  factory fromJson(Map<String, dynamic> json) => DeadTestRun(
    project: json['project'] as String,
    startedAt: DateTime.fromMillisecondsSinceEpoch(json['startedAt'] as int),
    bytes: json['bytes'] as int,
    death: TestRunDeath.values.namedOr(json['death'], TestRunDeath.unknown),
  );

  Map<String, dynamic> toJson() => {
    'project': project,
    'startedAt': startedAt.millisecondsSinceEpoch,
    'bytes': bytes,
    'death': death.name,
  };
}

/// What timed test runs hold in the temp directory, and what dead ones left
/// there over the past 7 days.
class const TestTempFiles({
  /// Oldest first.
  required final List<OngoingTestTempFolder> ongoing,

  /// Of dead runs, which the next run or the daily sweep removes.
  required final int notYetRemovedBytes,

  /// Newest first.
  required final List<DeadTestRun> deadRuns,
}) {
  factory fromJson(Map<String, dynamic> json) => TestTempFiles(
    ongoing: [
      for (final folder in json['ongoing'] as List<dynamic>)
        OngoingTestTempFolder.fromJson(folder as Map<String, dynamic>),
    ],
    notYetRemovedBytes: json['notYetRemovedBytes'] as int,
    deadRuns: [
      for (final run in json['deadRuns'] as List<dynamic>)
        DeadTestRun.fromJson(run as Map<String, dynamic>),
    ],
  );

  Map<String, dynamic> toJson() => {
    'ongoing': [for (final folder in ongoing) folder.toJson()],
    'notYetRemovedBytes': notYetRemovedBytes,
    'deadRuns': [for (final run in deadRuns) run.toJson()],
  };

  int get totalBytes =>
      ongoing.fold(notYetRemovedBytes, (total, folder) => total + folder.bytes);
}
