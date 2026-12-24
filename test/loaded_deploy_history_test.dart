import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/deploy/deploy_failure.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy_run_record.dart';
import 'package:workbench/deploy/loaded_deploy_history.dart';

/// History loaded a page at a time must read as if it had loaded at once.
void main() {
  final newestStart = DateTime(2026, 12, 24, 12);

  DeployRunRecord run(int index, DateTime startedAt, {bool failed = false}) =>
      DeployRunRecord(
        runId: 'run-$index',
        projectId: 'app-$index',
        projectName: 'app-$index',
        platform: DeployPlatform.ios,
        force: false,
        status: failed ? DeployJobStatus.failed : DeployJobStatus.succeeded,
        startedAt: startedAt,
        finishedAt: startedAt.add(const Duration(minutes: 1)),
        failure: failed
            ? const DeployFailure(
                step: DeployFailureStep.build,
                reason: 'broken',
              )
            : null,
      );

  /// Newest first, [apart] between starts; run 0 is the newest.
  List<DeployRunRecord> runsApart(Duration apart, int count) => [
    for (var index = 0; index < count; index++)
      run(index, newestStart.subtract(apart * index)),
  ];

  List<DeployRunRecord> pageOf(
    List<DeployRunRecord> ledger, {
    DateTime? startedBefore,
  }) => ledger
      .where(
        (run) => startedBefore == null || run.startedAt.isBefore(startedBefore),
      )
      .take(100)
      .toList();

  LoadedDeployHistory loadOlder(
    LoadedDeployHistory history,
    List<DeployRunRecord> ledger,
  ) {
    final DateTime startedBefore = history.runs.last.startedAt;
    return history.withOlder(
      pageOf(ledger, startedBefore: startedBefore),
      startedBefore: startedBefore,
    );
  }

  List<String> idsOf(LoadedDeployHistory history) => [
    for (final run in history.runs) run.runId,
  ];

  for (final count in [0, 1, 99, 100, 101, 200, 250]) {
    test('$count deploys all load, once each and in order', () {
      final ledger = runsApart(const Duration(hours: 1), count);
      var history = LoadedDeployHistory.none.withNewest(pageOf(ledger));
      for (var page = 0; page < 5 && !history.reachesFirstDeploy; page++) {
        history = loadOlder(history, ledger);
      }
      expect(history.reachesFirstDeploy, isTrue);
      expect(idsOf(history), [for (final run in ledger) run.runId]);
      expect(history.batches, hasLength(count));
    });
  }

  test('a batch split by the page edge shows only once it is whole', () {
    // Runs 95 to 104 are one batch, and its first run, 104, failed.
    final ledger = [
      ...runsApart(const Duration(hours: 1), 95),
      for (var index = 95; index < 105; index++)
        run(
          index,
          newestStart.subtract(Duration(hours: 95, minutes: 2 * index)),
          failed: index == 104,
        ),
    ];
    final newest = LoadedDeployHistory.none.withNewest(pageOf(ledger));
    expect(newest.batches, hasLength(95));
    expect(
      loadOlder(newest, ledger).batches.last.verdict,
      '1 of 10 deploys failed',
    );
  });

  test('new deploys leave no hole between the newest page and older ones', () {
    final all = runsApart(const Duration(hours: 1), 260);
    final before = all.sublist(3);
    final history = loadOlder(
      LoadedDeployHistory.none.withNewest(pageOf(before)),
      before,
    );
    expect(idsOf(history.withNewest(pageOf(all))), [
      for (final run in all.take(203)) run.runId,
    ]);
  });

  test('older pages are dropped when too much was deployed to join them', () {
    final all = runsApart(const Duration(hours: 1), 400);
    final before = all.sublist(150);
    final history = loadOlder(
      LoadedDeployHistory.none.withNewest(pageOf(before)),
      before,
    ).withNewest(pageOf(all));
    expect(idsOf(history), [for (final run in all.take(100)) run.runId]);
    expect(history.reachesFirstDeploy, isFalse);
  });

  test('a daemon from before paging ends the list instead of repeating it', () {
    final ledger = runsApart(const Duration(hours: 1), 150);
    final newest = LoadedDeployHistory.none.withNewest(pageOf(ledger));
    final history = newest.withOlder(
      pageOf(ledger),
      startedBefore: newest.runs.last.startedAt,
    );
    expect(idsOf(history), idsOf(newest));
    expect(history.reachesFirstDeploy, isTrue);
  });
}
