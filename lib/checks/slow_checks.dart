import 'package:ethan_utils/ethan_utils.dart';

/// What makes agents' checks slow, ranked, as the daemon reads it from the
/// timed test runs of the past 7 days.
class const SlowChecks({
  /// Most time cost in the past 7 days first.
  required final List<SlowCheck> ranked,

  /// The latest whole-suite run of the project whose suite cost the most time.
  required final WholeSuiteRun? costliestSuite,
  required final double loadAverage,
  required final int coreCount,
  required final int testRunsNow,
}) {
  factory fromJson(Map<String, dynamic> json) {
    final suite = json['costliestSuite'] as Map<String, dynamic>?;
    return SlowChecks(
      ranked: (json['ranked'] as List<dynamic>).mapL(
        (check) => SlowCheck.fromJson(check as Map<String, dynamic>),
      ),
      costliestSuite: suite == null ? null : WholeSuiteRun.fromJson(suite),
      loadAverage: (json['loadAverage'] as num).toDouble(),
      coreCount: json['coreCount'] as int,
      testRunsNow: json['testRunsNow'] as int,
    );
  }

  Map<String, Object?> toJson() => {
    'ranked': [for (final check in ranked) check.toJson()],
    'costliestSuite': costliestSuite?.toJson(),
    'loadAverage': loadAverage,
    'coreCount': coreCount,
    'testRunsNow': testRunsNow,
  };
}

class const WholeSuiteRun({
  required final String project,
  required final Duration length,
}) {
  factory fromJson(Map<String, dynamic> json) => WholeSuiteRun(
    project: json['project'] as String,
    length: Duration(milliseconds: json['ms'] as int),
  );

  Map<String, Object?> toJson() => {
    'project': project,
    'ms': length.inMilliseconds,
  };
}

/// One thing that makes checks slow, which Claude can be asked to fix.
sealed class const SlowCheck({
  /// What it cost in the past 7 days.
  required final Duration weekTotal,
}) {
  factory fromJson(Map<String, dynamic> json) {
    final weekTotal = Duration(milliseconds: json['weekMs'] as int);
    if (json['file'] case final String file) {
      return SlowTestFile(
        project: json['project'] as String,
        file: file,
        typicalRun: Duration(milliseconds: json['typicalMs'] as int),
        slowestTest: json['slowestTest'] as String?,
        slowestTestRun: Duration(milliseconds: json['slowestTestMs'] as int),
        weekTotal: weekTotal,
      );
    }
    return WholeSuitesSideBySide(
      overlappedRuns: json['overlappedRuns'] as int,
      wholeRuns: json['wholeRuns'] as int,
      weekTotal: weekTotal,
    );
  }

  String get title;

  String get scope;

  String get why;

  /// The first line of the feedback that asks for the fix, and how an open one
  /// is recognized.
  String get fixRequest;

  /// The whole feedback sent to Claude.
  String get fixFeedback;

  Map<String, Object?> toJson();
}

class const SlowTestFile({
  required final String project,
  required final String file,

  /// The median of its last [typicalOfRuns] runs, so that one run on a busy
  /// Mac does not list it.
  required final Duration typicalRun,
  required final String? slowestTest,
  required final Duration slowestTestRun,
  required super.weekTotal,
}) extends SlowCheck {
  /// A file whose [typicalRun] is longer than this is listed.
  static const slowFrom = Duration(seconds: 15);
  static const typicalOfRuns = 5;

  @override
  String get title =>
      file.split('/').last.replaceFirst(RegExp(r'(\.dart|\.test\.mjs)$'), '');

  @override
  String get scope => project;

  @override
  String get why => slowestTest == null
      ? 'No single test stands out'
      : 'Slowest test, ${slowestTestRun.formattedElapsed}: $slowestTest';

  @override
  String get fixRequest => 'Make the test file $file in $project faster.';

  @override
  String get fixFeedback =>
      '$fixRequest\nIt typically takes ${typicalRun.formattedElapsed} a run '
      '(${weekTotal.formattedElapsed} in the past 7 days). $why.\n'
      'Check as much as it checks now.';

  @override
  Map<String, Object?> toJson() => {
    'project': project,
    'file': file,
    'typicalMs': typicalRun.inMilliseconds,
    'slowestTest': slowestTest,
    'slowestTestMs': slowestTestRun.inMilliseconds,
    'weekMs': weekTotal.inMilliseconds,
  };
}

/// Whole test suites that ran at the same time and slowed each other down.
/// [weekTotal] is how long each of them ran beside another.
class const WholeSuitesSideBySide({
  required final int overlappedRuns,
  required final int wholeRuns,
  required super.weekTotal,
}) extends SlowCheck {
  @override
  String get title => 'Whole suites run side by side';

  @override
  String get scope => 'all apps';

  @override
  String get why =>
      '$overlappedRuns of $wholeRuns whole-suite runs shared this Mac';

  @override
  String get fixRequest => 'Limit how many whole test suites run at once.';

  @override
  String get fixFeedback =>
      '$fixRequest\nIn the past 7 days $why, for '
      '${weekTotal.formattedElapsed} in all.';

  @override
  Map<String, Object?> toJson() => {
    'overlappedRuns': overlappedRuns,
    'wholeRuns': wholeRuns,
    'weekMs': weekTotal.inMilliseconds,
  };
}
