import 'dart:typed_data';

import 'package:ethan_utils/ethan_utils.dart';

import 'deploy_platform.dart';
import 'deployed_changes.dart';
import 'deploy_run_record.dart';

/// Deploys that ran one after another, as when a whole fleet is queued at
/// once. The Deploys screen answers "did it succeed?" for a batch, not a run.
class DeployBatch._({
  /// Newest first; never empty.
  required final List<DeployRunRecord> runs,
}) {
  /// A deploy that starts this long after the previous one finished begins a
  /// new batch.
  static const newBatchAfter = Duration(minutes: 10);

  /// Groups [runs], which are newest first, into batches, newest first.
  ///
  /// The daemon runs one deploy at a time, so a run that never finished
  /// although a later one started was interrupted without a result. Those are
  /// left out.
  static List<DeployBatch> newestFirst(List<DeployRunRecord> runs) {
    final batchedRuns = <List<DeployRunRecord>>[];
    final explicitBatches = <String, List<DeployRunRecord>>{};
    List<DeployRunRecord>? batchByTime;
    for (final run in runs) {
      final batchId = run.batchId;
      if (batchId != null) {
        final batch = explicitBatches.putIfAbsent(batchId, () {
          final created = <DeployRunRecord>[];
          batchedRuns.add(created);
          return created;
        });
        batch.add(run);
        batchByTime = null;
        continue;
      }
      if (run.outcome == DeployOutcome.ongoing && batchedRuns.isNotEmpty) {
        continue;
      }
      final nextRun = batchByTime?.lastOrNull;
      final sameBatch =
          nextRun != null &&
          nextRun.startedAt.difference(run.finishedAt ?? run.startedAt) <
              newBatchAfter;
      if (sameBatch && batchByTime != null) {
        batchByTime.add(run);
      } else {
        batchByTime = [run];
        batchedRuns.add(batchByTime);
      }
    }
    return batchedRuns.mapL((runs) => DeployBatch._(runs: runs));
  }

  /// Stays the same while the batch grows.
  String get id => runs.first.batchId ?? runs.last.runId;

  DateTime get startedAt => runs.last.startedAt;

  /// Null while a deploy is ongoing.
  DateTime? get finishedAt {
    if (outcome == DeployOutcome.ongoing) return null;
    return runs
        .map((run) => run.finishedAt ?? run.startedAt)
        .reduce((left, right) => left.isAfter(right) ? left : right);
  }

  /// The newest run of each app on each platform, by app name. A deploy that
  /// failed and was done again within the batch counts once, by its last try.
  late final List<DeployRunRecord> latestRuns = _latestRunPerTarget();

  List<DeployRunRecord> _latestRunPerTarget() {
    final latestByTarget = <String, DeployRunRecord>{};
    for (final run in runs) {
      latestByTarget.putIfAbsent(
        '${run.appName}:${run.platform.name}',
        () => run,
      );
    }
    return latestByTarget.values.toList()
      ..sort((left, right) => left.appName.compareTo(right.appName));
  }

  /// The last failure of each app and platform that a later try in the batch
  /// got past, by app name.
  List<DeployRunRecord> get retriedRuns => [
    for (final DeployRunRecord last in latestRuns)
      if (last.outcome == DeployOutcome.succeeded)
        ?runs
            .where(
              (run) =>
                  run.appName == last.appName &&
                  run.platform == last.platform &&
                  run.outcome == DeployOutcome.failed,
            )
            .firstOrNull,
  ];

  /// This batch's deploys of one project, or null where it had none.
  DeployBatch? onlyProject(String projectId) {
    final List<DeployRunRecord> ofProject = runs.whereL(
      (run) => run.projectId == projectId,
    );
    return ofProject.isEmpty ? null : DeployBatch._(runs: ofProject);
  }

  List<String> get appNames =>
      latestRuns.map((run) => run.appName).toSet().toList();

  /// The app's icon on either platform. Null when neither project has one, as
  /// for a project that has since been removed.
  Uint8List? iconOf(String appName, Map<String, Uint8List> iconsByProjectId) =>
      runs
          .where((run) => run.appName == appName)
          .map((run) => iconsByProjectId[run.projectId])
          .nonNulls
          .firstOrNull;

  DeployRunRecord? latestRunOf(String appName, DeployPlatform platform) =>
      latestRuns
          .where((run) => run.appName == appName && run.platform == platform)
          .firstOrNull;

  /// What was new in the app on each platform. A deploy that found nothing
  /// changed put in nothing.
  Iterable<DeployedChanges> changesIn(String appName) => latestRuns
      .where(
        (run) =>
            run.appName == appName && run.outcome != DeployOutcome.unchanged,
      )
      .map((run) => run.changes)
      .nonNulls;

  int countOf(DeployOutcome outcome) =>
      latestRuns.where((run) => run.outcome == outcome).length;

  List<DeployRunRecord> get failedRuns =>
      latestRuns.whereL((run) => run.outcome == DeployOutcome.failed);

  /// What matters most about the batch: still going, then any failure, then
  /// any that this version cannot tell, then any cancel, then any app the iPhone did not get. Unchanged only when nothing in it needed deploying.
  DeployOutcome get outcome {
    for (final decisive in const [
      DeployOutcome.ongoing,
      DeployOutcome.failed,
      DeployOutcome.unknown,
      DeployOutcome.cancelled,
      DeployOutcome.notOnPhone,
      DeployOutcome.succeeded,
    ]) {
      if (countOf(decisive) > 0) return decisive;
    }
    return DeployOutcome.unchanged;
  }

  /// The answer in one sentence: `All 16 deploys succeeded`.
  String get verdict {
    final int total = latestRuns.length;
    return switch (outcome) {
      DeployOutcome.ongoing => _progressVerdict,
      DeployOutcome.failed =>
        total == 1
            ? 'Deploy failed'
            : '${failedRuns.length} of $total deploys failed',
      DeployOutcome.unknown =>
        total == 1
            ? 'Deploy status unknown'
            : '${countOf(DeployOutcome.unknown)} of $total deploys '
                  'have an unknown status',
      DeployOutcome.cancelled =>
        total == 1
            ? 'Deploy cancelled'
            : '${countOf(DeployOutcome.cancelled)} of $total deploys cancelled',
      DeployOutcome.notOnPhone =>
        total == 1
            ? 'Built, not on iPhone'
            : '${countOf(DeployOutcome.notOnPhone)} of $total deploys '
                  'not on iPhone',
      DeployOutcome.unchanged => 'Nothing to deploy',
      DeployOutcome.succeeded => switch (total) {
        1 => 'Deploy succeeded',
        2 => 'Both deploys succeeded',
        _ => 'All $total deploys succeeded',
      },
    };
  }

  String get _progressVerdict {
    final DeployRunRecord ongoing = latestRuns.firstWhere(
      (run) => run.outcome == DeployOutcome.ongoing,
    );
    if (failedRuns.isNotEmpty) {
      return '${failedRuns.length} failed, deploying ${ongoing.appName}';
    }
    final int done = latestRuns.length - 1;
    if (done == 0) return 'Deploying ${ongoing.appName}';
    return '$done done, deploying ${ongoing.appName}';
  }

  /// The outcome in a word or two for a one-line row: `16`, `2 failed`,
  /// `2 · 1 retried`.
  String get shortVerdict => retriedRuns.isEmpty
      ? _shortOutcome
      : '$_shortOutcome · ${retriedRuns.length} retried';

  String get _shortOutcome => switch (outcome) {
    DeployOutcome.ongoing => 'Deploying',
    DeployOutcome.failed => '${failedRuns.length} failed',
    DeployOutcome.unknown => '${countOf(DeployOutcome.unknown)} unknown',
    DeployOutcome.cancelled => '${countOf(DeployOutcome.cancelled)} cancelled',
    DeployOutcome.notOnPhone =>
      '${countOf(DeployOutcome.notOnPhone)} not on iPhone',
    DeployOutcome.unchanged => outcome.label,
    DeployOutcome.succeeded => '${latestRuns.length}',
  };
}
