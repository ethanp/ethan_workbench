import 'dart:math';

import 'package:collection/collection.dart';
import 'package:path/path.dart' as path;

import '../checks/test_run_log.dart';
import '../checks/timed_test_run_record.dart';
import '../release_train/feedback_copies.dart';
import '../release_train/json_lines.dart';
import '../release_train/later_deploys.dart';
import '../release_train/recorded_train.dart';
import '../release_train/train_check.dart';
import '../release_train/train_queue.dart';
import 'factory_timeline_record.dart';

/// Reads what the bays and the release train did, and what was installed.
class const FactoryTimelineReader(
  /// `Active/`.
  final String codeRoot, {

  /// The feedback service's answer to `GET /bay-stints?since=`.
  required final Future<Map<String, dynamic>> Function(DateTime since)
  fetchBayStints,

  /// Those that ended after a time or still run, oldest first.
  required final Future<List<InstallRun>> Function(DateTime since) listInstalls,

  /// When the first deploy on record began; null without any.
  required final Future<DateTime?> Function() readFirstInstall,
  required final TestRunLog testRunLog,
}) {
  /// What was going on between [since] and [now], whole even when it began
  /// before.
  Future<FactoryTimelineRecord> read({
    required DateTime since,
    required DateTime now,
  }) async {
    final (stints, testRuns, installs, firstInstall) = await (
      fetchBayStints(since),
      testRunLog.runsSince(since),
      listInstalls(since),
      readFirstInstall(),
    ).wait;
    final FeedbackCopies copies = FeedbackCopies(codeRoot);
    final TrainQueue queue = TrainQueue(copies.root);
    final List<Map<String, dynamic>> trainSteps = JsonLines(
      path.join(queue.folder, 'timings.jsonl'),
    ).read();
    final List<RecordedTrain> finished = RecordedTrain.finishedIn(trainSteps);
    return FactoryTimelineRecord(
      sessions: _inBays(
        stints['stints'] as List<dynamic>,
        testRuns.where((run) => !run.isForTrain).toList(),
        now,
      ),
      trains: _trainsSince(
        since,
        finished: finished,
        trainSteps: trainSteps,
        queue: queue,
        copies: copies,
      ),
      installs: installs,
      earliest: [?firstInstall, ?finished.firstOrNull?.startedAt].minOrNull,
    );
  }

  /// Which bay a session took is not recorded, so each goes in the first one
  /// free when it began, or the one it had before if that is free.
  List<SessionRun> _inBays(
    List<dynamic> stints,
    List<TimedTestRun> testRuns,
    DateTime now,
  ) {
    final List<DateTime> freeFrom = [];
    final Map<String, int> lastBayOf = {};
    final List<SessionRun> sessions = [];
    final List<Map<String, dynamic>> oldestFirst =
        stints.cast<Map<String, dynamic>>().toList()..sort(
          (left, right) => (left['startedAt'] as String).compareTo(
            right['startedAt'] as String,
          ),
        );
    for (final stint in oldestFirst) {
      final String claudeSession = stint['claudeSession'] as String;
      final DateTime startedAt = DateTime.parse(stint['startedAt'] as String);
      final DateTime? endedAt = DateTime.tryParse(
        stint['endedAt'] as String? ?? '',
      );
      final int? before = lastBayOf[claudeSession];
      int bay = before != null && !freeFrom[before].isAfter(startedAt)
          ? before
          : freeFrom.indexWhere((free) => !free.isAfter(startedAt));
      if (bay < 0) {
        bay = freeFrom.length;
        freeFrom.add(startedAt);
      }
      // One still at work has its bay past anything that can start.
      freeFrom[bay] = endedAt ?? now.add(const Duration(days: 1));
      lastBayOf[claudeSession] = bay;
      sessions.add(
        SessionRun(
          bay: bay,
          itemIds: (stint['itemIds'] as List<dynamic>).cast<String>(),
          startedAt: startedAt,
          endedAt: endedAt,
          testRuns: TimelineSpan.covered([
            for (final run in testRuns)
              // `claude agents` calls a session by the start of its id.
              if (run.session?.startsWith(claudeSession) ?? false)
                ?TimelineSpan(
                  from: run.startedAt,
                  to: run.endedAt,
                ).within(startedAt, endedAt ?? now),
          ]),
        ),
      );
    }
    return sessions;
  }

  List<TrainRun> _trainsSince(
    DateTime since, {
    required List<RecordedTrain> finished,
    required List<Map<String, dynamic>> trainSteps,
    required TrainQueue queue,
    required FeedbackCopies copies,
  }) {
    final RunningTrain? running = queue.running();
    final Map<DateTime, List<LaterDeploy>> laterDeploys = LaterDeploys(
      queue.folder,
    ).byTrainStart(finished);
    return [
      for (final train in finished)
        if (train.startedAt.add(train.length).isAfter(since))
          TrainRun(
            startedAt: train.startedAt,
            endedAt: train.startedAt.add(train.length),
            itemIdStarts: train.itemIdStarts,
            deployJobIds: {
              ...train.deployJobIds,
              for (final deploy
                  in laterDeploys[train.startedAt] ?? const <LaterDeploy>[])
                deploy.jobId,
            }.toList(),
            jobIdsAfterWorkout: [
              for (final deploy
                  in laterDeploys[train.startedAt] ?? const <LaterDeploy>[])
                if (deploy.isAfterWorkout) deploy.jobId,
            ],
            testRuns: _testRunsOf(train.steps),
          ),
      if (running != null)
        TrainRun(
          startedAt: DateTime.parse(running.startedAt),
          endedAt: null,
          itemIdStarts: [
            for (final rider in running.riders)
              ...copies.sharersOf(rider.substring(0, rider.indexOf(' '))),
          ],
          deployJobIds: const [],
          testRuns: _testRunsOf(
            RecordedTrain.stepsUnderWay(trainSteps, running.startedAt),
          ),
        ),
    ];
  }

  List<TimelineSpan> _testRunsOf(List<Map<String, dynamic>> steps) =>
      TimelineSpan.covered([
        for (final step in steps)
          if (TrainCheckKind.isTestRunStep(step['step'] as String))
            TimelineSpan(
              from: DateTime.parse(step['at'] as String),
              to: DateTime.parse(step['at'] as String).add(
                Duration(
                  milliseconds: max(
                    0,
                    ((step['seconds'] as num) * 1000).round(),
                  ),
                ),
              ),
            ),
      ]);
}
