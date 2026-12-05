import 'package:ethan_utils/ethan_utils.dart';

import 'deploy_checklist.dart';
import 'deploy_job.dart';
import 'deploy_platform.dart';
import 'deploy_run_record.dart';

/// Typical wall-clock duration from past successful deploys of one app/platform.
abstract final class DeployDurationEstimate() {
  /// Median elapsed among recent successful runs for [projectId]/[platform].
  ///
  /// Prefers runs matching [force] when at least two such samples exist;
  /// otherwise uses all successful runs for that project/platform.
  static Duration? medianSuccessful({
    required List<DeployRunRecord> runs,
    required String projectId,
    required DeployPlatform platform,
    bool? force,
    int maxSamples = 12,
  }) {
    final samples = _recentSuccessfulRuns(
      runs: runs,
      projectId: projectId,
      platform: platform,
      force: force,
      maxSamples: maxSamples,
    );
    return _median(samples.mapL((run) => run.elapsed));
  }

  /// Median wall time of each stage (by checklist stage id) over the same
  /// recent successful runs as [medianSuccessful]. A stage a run never
  /// completed (skipped, or recorded before stage times were kept) adds no
  /// sample, so stages with no history are absent.
  static Map<String, Duration> typicalStageDurations({
    required List<DeployRunRecord> runs,
    required String projectId,
    required DeployPlatform platform,
    bool? force,
    int maxSamples = 12,
  }) {
    final samples = _recentSuccessfulRuns(
      runs: runs,
      projectId: projectId,
      platform: platform,
      force: force,
      maxSamples: maxSamples,
    );
    final stageIds = {for (final run in samples) ...run.stageDurations.keys};
    return {
      for (final stageId in stageIds)
        stageId: _median([
          for (final run in samples)
            if (run.stageDurations[stageId] != null)
              run.stageDurations[stageId]!,
        ])!,
    };
  }

  /// Time left for [job] built from its stages: the running stage's typical
  /// time minus what it has used (never below zero), plus the typical time
  /// of every stage still to come. Null when a stage still to run has no
  /// typical time yet, so the caller can fall back to a whole-run estimate.
  static Duration? remainingFromStages({
    required DeployJob job,
    required Map<String, Duration> typicalStageDurations,
    DateTime? now,
  }) {
    if (typicalStageDurations.isEmpty || job.checklist.isEmpty) return null;
    final DateTime at = now ?? DateTime.now();
    var remaining = Duration.zero;
    for (final item in job.checklist) {
      if (item.status == DeployChecklistItemStatus.done ||
          item.status == DeployChecklistItemStatus.skipped) {
        continue;
      }
      final Duration? typical = typicalStageDurations[item.id];
      if (typical == null) return null;
      if (item.status != DeployChecklistItemStatus.active) {
        remaining += typical;
        continue;
      }
      final Duration left = typical - at.difference(item.startedAt ?? at);
      if (!left.isNegative) remaining += left;
    }
    return remaining;
  }

  static List<DeployRunRecord> _recentSuccessfulRuns({
    required List<DeployRunRecord> runs,
    required String projectId,
    required DeployPlatform platform,
    required bool? force,
    required int maxSamples,
  }) {
    final forTarget = [
      for (final run in runs)
        if (run.projectId == projectId &&
            run.platform == platform &&
            run.status == DeployJobStatus.succeeded &&
            run.finishedAt != null)
          run,
    ];
    var samples = forTarget;
    if (force != null) {
      final forceMatched = [
        for (final run in forTarget)
          if (run.force == force) run,
      ];
      if (forceMatched.length >= 2) samples = forceMatched;
    }
    return samples.take(maxSamples).toList();
  }

  static Duration? _median(List<Duration> durations) {
    if (durations.isEmpty) return null;
    final sorted = [...durations]..sort((left, right) => left.compareTo(right));
    final middle = sorted.length ~/ 2;
    if (sorted.length.isOdd) return sorted[middle];
    return Duration(
      microseconds:
          (sorted[middle - 1].inMicroseconds + sorted[middle].inMicroseconds) ~/
          2,
    );
  }

  /// Typical duration minus elapsed since [startedAt]; zero when overdue.
  static Duration? remaining({
    required Duration typical,
    required DateTime startedAt,
    DateTime? now,
  }) {
    final elapsed = (now ?? DateTime.now()).difference(startedAt);
    final left = typical - elapsed;
    if (left.isNegative) return Duration.zero;
    return left;
  }
}
