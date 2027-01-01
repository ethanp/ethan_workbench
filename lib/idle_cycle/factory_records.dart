import 'package:collection/collection.dart';
import 'package:path/path.dart' as path;

import '../checks/timed_test_run_record.dart';
import '../deploy/deploy_run_record.dart';
import '../feedback/received_feedback.dart';
import '../release_train/recorded_train.dart';

/// What the factory's own records show went wrong or cost time, counted and
/// grouped by plain code, so that a session reads only the groups that matter.
class const FactoryRecords({
  required final List<ReceivedFeedback> feedback,
  required final List<TimedTestRun> testRuns,
  required final List<DeployRunRecord> deploys,
  required final List<RecordedTrain> trains,
}) {
  /// Of each group, this many of its worst are named.
  static const _named = 3;

  /// Campaigns' own sessions are worth an idle cycle's work only once they use
  /// more than this share of all tokens.
  static const campaignShareWorthWork = 0.25;

  /// A line for each group with anything in it, from what happened after
  /// [since]: of [app], its folder under `Flutter/`, or of all when null, which
  /// is the factory's.
  List<String> groupsSince(DateTime since, {required String? app}) => [
    ?_followUps(since, app),
    ?_questions(since, app),
    ?_failedTestFiles(since, app),
    ?_slowestTestFiles(since, app),
    ?_failedDeploys(since, app),
    if (app == null) ?_slowestTrainSteps(since),
  ];

  /// What part of the tokens of the items at work after [since] went to
  /// campaigns' steps, idle cycles included.
  double campaignShareSince(DateTime since) {
    int tokensOf(Iterable<ReceivedFeedback> items) => items
        .where((item) => (item.resolvedAt ?? since).isAfter(since))
        .map((item) => item.progress?.tokens?.total ?? 0)
        .sum;
    final int all = tokensOf(feedback);
    return all == 0
        ? 0
        : tokensOf(feedback.where((item) => item.campaignId != null)) / all;
  }

  /// What campaigns filed is left out: an idle cycle does not work on itself.
  Iterable<ReceivedFeedback> _sentBy(String? app) => feedback.where(
    (item) =>
        item.campaignId == null &&
        (app == null || item.app.toLowerCase() == app),
  );

  String? _followUps(DateTime since, String? app) =>
      _worst('Follow-ups you sent on feedback', {
        for (final item in _sentBy(app))
          item.id: item.conversation
              .where((said) => said.isFollowUp && said.at.isAfter(since))
              .length,
      });

  String? _questions(DateTime since, String? app) =>
      _worst('Questions and permission prompts you answered', {
        for (final item in _sentBy(app))
          item.id: item.conversation
              .where((said) => said.isAnswer && said.at.isAfter(since))
              .length,
      });

  Iterable<TimedTestRun> _runsOf(DateTime since, String? app) => testRuns.where(
    (run) =>
        run.startedAt.isAfter(since) &&
        (app == null || path.basename(run.project) == app),
  );

  static String _testFile(TimedTestRun run, TimedTestFile file) =>
      '${path.basename(run.project)}/${file.file}';

  /// Runs of several files do not say which one failed, so each is named.
  String? _failedTestFiles(DateTime since, String? app) {
    final Map<String, int> failures = {};
    for (final run in _runsOf(since, app)) {
      if (run.outcome != 'failed' || run.isWholeSuite) continue;
      for (final file in run.files) {
        failures.update(
          _testFile(run, file),
          (count) => count + 1,
          ifAbsent: () => 1,
        );
      }
    }
    return _worst('Failed runs, by the test files in them', failures);
  }

  String? _slowestTestFiles(DateTime since, String? app) {
    final Map<String, List<Duration>> lengths = {};
    for (final run in _runsOf(since, app)) {
      for (final file in run.files) {
        lengths.putIfAbsent(_testFile(run, file), () => []).add(file.length);
      }
    }
    int secondsOf(List<Duration> runs) =>
        runs.map((length) => length.inSeconds).sum;
    final Iterable<MapEntry<String, List<Duration>>> worst = lengths.entries
        .sorted((a, b) => secondsOf(b.value) - secondsOf(a.value))
        .take(_named);
    if (worst.isEmpty) return null;
    return 'Test files that took the most time: ${[for (final MapEntry(key: file, value: runs) in worst) '$file (${(secondsOf(runs) / 60).toStringAsFixed(1)} min in ${runs.length} runs)'].join(', ')}';
  }

  String? _failedDeploys(DateTime since, String? app) {
    final Map<String, int> failures = {};
    for (final deploy in deploys) {
      if (deploy.outcome != DeployOutcome.failed ||
          !deploy.startedAt.isAfter(since) ||
          app != null && deploy.projectId.split('/').first != app) {
        continue;
      }
      failures.update(
        deploy.projectName,
        (count) => count + 1,
        ifAbsent: () => 1,
      );
    }
    return _worst('Failed deploys', failures);
  }

  String? _slowestTrainSteps(DateTime since) {
    final Map<String, int> seconds = {};
    for (final train in trains) {
      if (!train.startedAt.isAfter(since)) continue;
      for (final step in train.steps) {
        seconds.update(
          step['step'] as String,
          (sum) => sum + (step['seconds'] as num).round(),
          ifAbsent: () => (step['seconds'] as num).round(),
        );
      }
    }
    return _worst('Seconds of release trains, by step', seconds);
  }

  /// `title: 7 (a 4, b 2, c 1)`, or null when nothing was counted.
  static String? _worst(String title, Map<String, int> counts) {
    final int total = counts.values.sum;
    if (total == 0) return null;
    final Iterable<String> worst = counts.entries
        .where((entry) => entry.value > 0)
        .sorted((a, b) => b.value - a.value)
        .take(_named)
        .map((entry) => '${entry.key} ${entry.value}');
    return '$title: $total (${worst.join(', ')})';
  }
}
