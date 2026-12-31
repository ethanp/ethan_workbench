import 'dart:math';

/// One test file's time in one run.
class const TimedTestFile({
  required final String file,
  required final Duration length,
  required final String? slowestTest,
  required final Duration slowestTestRun,
}) {
  factory fromJson(Map<String, dynamic> json) => TimedTestFile(
    file: json['file'] as String,
    length: Duration(milliseconds: json['ms'] as int),
    slowestTest: json['slowestTest'] as String?,
    slowestTestRun: Duration(
      milliseconds: max(0, json['slowestTestMs'] as int),
    ),
  );

  Map<String, dynamic> toJson() => {
    'file': file,
    'ms': length.inMilliseconds,
    'slowestTest': ?slowestTest,
    'slowestTestMs': slowestTestRun.inMilliseconds,
  };
}

/// One run that `scripts/timed_test` timed, as it is kept in
/// `~/.claude/test-times/` for 7 days.
class const TimedTestRun({
  required final String project,
  required final DateTime startedAt,
  required final DateTime endedAt,
  required final bool isWholeSuite,
  required final List<TimedTestFile> files,

  /// The Mac's load while it ran; null for a run timed before it was noted.
  required final double? load,

  /// macOS's memory pressure level, the higher of as it began and ended: 1
  /// normal, 2 warning, 4 critical. Null for a run timed before it was noted.
  required final int? memoryPressure,

  /// What it waited for a test slot, before [startedAt].
  final Duration waited = Duration.zero,

  /// `passed`, `failed`, or `stopped` for a run that was stopped, waiting or
  /// running, which is kept with no files.
  final String outcome = 'passed',

  /// The Claude Code session that ran it, or null.
  final String? session,
  final List<String> feedbackIds = const [],
  final bool isForTrain = false,
}) {
  factory fromJson(Map<String, dynamic> json) => TimedTestRun(
    project: json['project'] as String,
    startedAt: DateTime.fromMillisecondsSinceEpoch(json['startedAt'] as int),
    endedAt: DateTime.fromMillisecondsSinceEpoch(json['endedAt'] as int),
    isWholeSuite: json['isWholeSuite'] as bool,
    load: (json['load'] as num?)?.toDouble(),
    memoryPressure: json['memoryPressure'] as int?,
    files: [
      for (final file in json['files'] as List<dynamic>)
        TimedTestFile.fromJson(file as Map<String, dynamic>),
    ],
    waited: Duration(milliseconds: json['waitedMs'] as int? ?? 0),
    outcome: json['outcome'] as String? ?? 'passed',
    session: json['session'] as String?,
    feedbackIds: (json['feedbackIds'] as List<dynamic>? ?? const [])
        .cast<String>(),
    isForTrain: json['isForTrain'] as bool? ?? false,
  );

  Map<String, dynamic> toJson() => {
    'project': project,
    'startedAt': startedAt.millisecondsSinceEpoch,
    'endedAt': endedAt.millisecondsSinceEpoch,
    'load': load,
    'memoryPressure': memoryPressure,
    'waitedMs': waited.inMilliseconds,
    'outcome': outcome,
    'session': session,
    'feedbackIds': feedbackIds,
    'isForTrain': isForTrain,
    'isWholeSuite': isWholeSuite,
    'files': [for (final file in files) file.toJson()],
  };

  Duration get length => endedAt.difference(startedAt);

  /// Whether so much else was running that its times say little about its
  /// tests: more than twice [coreCount] waiting to run.
  bool isOverloaded({required int coreCount}) => (load ?? 0) > 2 * coreCount;

  /// How long this run shared the Mac with any of [others], which may include
  /// itself.
  Duration timeBeside(List<TimedTestRun> others) {
    final List<TimedTestRun> overlapping = [
      for (final other in others)
        if (!identical(other, this) &&
            other.startedAt.isBefore(endedAt) &&
            other.endedAt.isAfter(startedAt))
          other,
    ]..sort((a, b) => a.startedAt.compareTo(b.startedAt));
    var countedUntil = startedAt;
    var shared = Duration.zero;
    for (final other in overlapping) {
      final DateTime from = other.startedAt.isAfter(countedUntil)
          ? other.startedAt
          : countedUntil;
      final DateTime until = other.endedAt.isBefore(endedAt)
          ? other.endedAt
          : endedAt;
      if (!until.isAfter(from)) continue;
      shared += until.difference(from);
      countedUntil = until;
    }
    return shared;
  }
}
