import 'package:workbench/deploy/deploy_checklist.dart';
import 'package:workbench/deploy/deploy_duration_estimate.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy_run_record.dart';
import 'package:flutter_test/flutter_test.dart';

final DateTime _start = DateTime(2026, 1, 1, 10);

DeployChecklistItem _stage(
  String id,
  DeployChecklistItemStatus status, {
  int? startedSecond,
  int? finishedSecond,
}) {
  return DeployChecklistItem(
    id: id,
    label: id,
    status: status,
    startedAt: startedSecond == null
        ? null
        : _start.add(Duration(seconds: startedSecond)),
    finishedAt: finishedSecond == null
        ? null
        : _start.add(Duration(seconds: finishedSecond)),
  );
}

DeployJob _jobWith(List<DeployChecklistItem> checklist) => DeployJob(
  jobId: 'job',
  projectId: 'books',
  projectName: 'books',
  platform: DeployPlatform.ios,
  force: false,
  status: DeployJobStatus.running,
  log: '',
  createdAt: _start,
  checklist: checklist,
);

DeployRunRecord _run(Map<String, int> stageSeconds) => DeployRunRecord(
  runId: 'run',
  projectId: 'books',
  projectName: 'books',
  platform: DeployPlatform.ios,
  force: false,
  status: DeployJobStatus.succeeded,
  startedAt: _start,
  finishedAt: _start.add(const Duration(minutes: 1)),
  stageDurations: {
    for (final entry in stageSeconds.entries)
      entry.key: Duration(seconds: entry.value),
  },
);

void main() {
  test('a job reports the wall time of stages that completed', () {
    final DeployJob job = _jobWith([
      _stage(
        'resolving',
        DeployChecklistItemStatus.done,
        startedSecond: 0,
        finishedSecond: 7,
      ),
      _stage('building', DeployChecklistItemStatus.active, startedSecond: 7),
      _stage('installing', DeployChecklistItemStatus.pending),
    ]);

    expect(job.stageDurations, {'resolving': const Duration(seconds: 7)});
  });

  test('stage times survive the ledger JSON round trip', () {
    final String json = DeployRunRecord.stageDurationsToJson({
      'building': const Duration(seconds: 41),
    });

    expect(DeployRunRecord.stageDurationsFromJson(json), {
      'building': const Duration(seconds: 41),
    });
    expect(DeployRunRecord.stageDurationsFromJson(null), isEmpty);
  });

  test('typical stage time is the median over recent runs', () {
    final Map<String, Duration> typical =
        DeployDurationEstimate.typicalStageDurations(
          runs: [
            _run({'building': 40, 'installing': 10}),
            _run({'building': 60, 'installing': 12}),
            _run({'building': 200, 'installing': 11}),
            _run({}),
          ],
          projectId: 'books',
          platform: DeployPlatform.ios,
        );

    expect(typical['building'], const Duration(seconds: 60));
    expect(typical['installing'], const Duration(seconds: 11));
  });

  test('time left is the running stage remainder plus stages to come', () {
    final DeployJob job = _jobWith([
      _stage(
        'resolving',
        DeployChecklistItemStatus.done,
        startedSecond: 0,
        finishedSecond: 5,
      ),
      _stage('building', DeployChecklistItemStatus.active, startedSecond: 5),
      _stage('installing', DeployChecklistItemStatus.pending),
    ]);

    final Duration? remaining = DeployDurationEstimate.remainingFromStages(
      job: job,
      typicalStageDurations: {
        'resolving': const Duration(seconds: 5),
        'building': const Duration(seconds: 40),
        'installing': const Duration(seconds: 10),
      },
      now: _start.add(const Duration(seconds: 25)),
    );

    expect(remaining, const Duration(seconds: 30));
  });

  test('an overdue running stage counts as zero, not negative', () {
    final DeployJob job = _jobWith([
      _stage('building', DeployChecklistItemStatus.active, startedSecond: 0),
      _stage('installing', DeployChecklistItemStatus.pending),
    ]);

    final Duration? remaining = DeployDurationEstimate.remainingFromStages(
      job: job,
      typicalStageDurations: {
        'building': const Duration(seconds: 40),
        'installing': const Duration(seconds: 10),
      },
      now: _start.add(const Duration(seconds: 90)),
    );

    expect(remaining, const Duration(seconds: 10));
  });

  test('no estimate while a stage still to run has no history', () {
    final DeployJob job = _jobWith([
      _stage('building', DeployChecklistItemStatus.active, startedSecond: 0),
      _stage('installing', DeployChecklistItemStatus.pending),
    ]);

    expect(
      DeployDurationEstimate.remainingFromStages(
        job: job,
        typicalStageDurations: {'building': const Duration(seconds: 40)},
      ),
      isNull,
    );
    expect(
      DeployDurationEstimate.remainingFromStages(
        job: job,
        typicalStageDurations: const {},
      ),
      isNull,
    );
  });
}
