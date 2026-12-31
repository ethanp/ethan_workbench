import 'package:clock/clock.dart';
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
    return _wholeRunSpreadOfApp(
      runs: runs,
      projectId: projectId,
      platform: platform,
      force: force,
      maxSamples: maxSamples,
    )?.typical;
  }

  /// Shortest, typical and longest whole-run time for the app, or when it
  /// has no successful deploy yet (new or renamed app), for the platform's
  /// most recent successful deploys of any app.
  static DurationSpread? wholeRunSpreadWithPlatformFallback({
    required List<DeployRunRecord> runs,
    required String projectId,
    required DeployPlatform platform,
    bool? force,
    int maxSamples = 12,
  }) {
    final DurationSpread? ownSpread = _wholeRunSpreadOfApp(
      runs: runs,
      projectId: projectId,
      platform: platform,
      force: force,
      maxSamples: maxSamples,
    );
    if (ownSpread != null) return ownSpread;
    final platformElapsed = [
      for (final run in runs)
        if (run.platform == platform &&
            run.status == DeployJobStatus.succeeded &&
            run.finishedAt != null)
          run.elapsed,
    ];
    return DurationSpread.from(platformElapsed.take(maxSamples).toList());
  }

  static DurationSpread? _wholeRunSpreadOfApp({
    required List<DeployRunRecord> runs,
    required String projectId,
    required DeployPlatform platform,
    required bool? force,
    required int maxSamples,
  }) {
    final samples = _recentSuccessfulRuns(
      runs: runs,
      projectId: projectId,
      platform: platform,
      force: force,
      maxSamples: maxSamples,
    );
    return DurationSpread.from(samples.mapL((run) => run.elapsed));
  }

  /// Median wall time of each stage (by checklist stage id) over the same
  /// recent successful runs as [medianSuccessful].
  static Map<String, Duration> typicalStageDurations({
    required List<DeployRunRecord> runs,
    required String projectId,
    required DeployPlatform platform,
    bool? force,
    int maxSamples = 12,
  }) {
    final spreads = stageSpreads(
      runs: runs,
      projectId: projectId,
      platform: platform,
      force: force,
      maxSamples: maxSamples,
    );
    return {
      for (final entry in spreads.entries) entry.key: entry.value.typical,
    };
  }

  /// Shortest, typical and longest wall time of each stage (by checklist
  /// stage id) over the same recent successful runs as [medianSuccessful]. A
  /// stage a run never completed (skipped, or recorded before stage times
  /// were kept) adds no sample, so stages with no history are absent.
  static Map<String, DurationSpread> stageSpreads({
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
        stageId: DurationSpread.from([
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
  ///
  /// A running stage already past its typical time counts down to its
  /// [longestStageDurations] entry instead (zero once past that too), since
  /// a slow install is usually still short of the slowest one seen.
  static Duration? remainingFromStages({
    required DeployJob job,
    required Map<String, Duration> typicalStageDurations,
    Map<String, Duration> longestStageDurations = const {},
    DateTime? now,
  }) {
    if (typicalStageDurations.isEmpty || job.checklist.isEmpty) return null;
    final DateTime at = now ?? clock.now();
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
      final Duration used = at.difference(item.startedAt ?? at);
      final Duration left = typical - used;
      if (!left.isNegative) {
        remaining += left;
        continue;
      }
      final Duration? longest = longestStageDurations[item.id];
      if (longest == null) continue;
      final Duration leftOfLongest = longest - used;
      if (!leftOfLongest.isNegative) remaining += leftOfLongest;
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

  /// Typical duration minus elapsed since [startedAt]. When overdue, counts
  /// down to [longest] if given; zero once past that too.
  static Duration? remaining({
    required Duration typical,
    required DateTime startedAt,
    Duration? longest,
    DateTime? now,
  }) {
    final elapsed = (now ?? clock.now()).difference(startedAt);
    final left = typical - elapsed;
    if (!left.isNegative) return left;
    if (longest == null) return Duration.zero;
    final leftOfLongest = longest - elapsed;
    if (leftOfLongest.isNegative) return Duration.zero;
    return leftOfLongest;
  }
}

/// Time left until the whole deploy queue finishes.
class const DeployQueueEstimate({
  required final Duration remaining,

  /// True when some queued deploy has no estimate, so [remaining] is a floor.
  required final bool isPartial,
});

/// Shortest, typical (median) and longest of a set of observed durations.
class const DurationSpread({
  required final Duration shortest,
  required final Duration typical,
  required final Duration longest,
}) {
  /// Null when [durations] is empty.
  static DurationSpread? from(List<Duration> durations) {
    if (durations.isEmpty) return null;
    final sorted = [...durations]..sort((left, right) => left.compareTo(right));
    final middle = sorted.length ~/ 2;
    return DurationSpread(
      shortest: sorted.first,
      typical: sorted.length.isOdd
          ? sorted[middle]
          : Duration(
              microseconds:
                  (sorted[middle - 1].inMicroseconds +
                      sorted[middle].inMicroseconds) ~/
                  2,
            ),
      longest: sorted.last,
    );
  }
}
