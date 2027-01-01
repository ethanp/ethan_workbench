import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/deploy/deploy_batch.dart';
import 'package:workbench/deploy/deploy_failure.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy_run_record.dart';

void main() {
  final DateTime eightPm = DateTime(2026, 12, 23, 20);

  DeployRunRecord run(
    String projectName, {
    required int startMinute,
    int? finishMinute,
    DeployPlatform platform = DeployPlatform.ios,
    DeployJobStatus status = DeployJobStatus.succeeded,
    Map<String, Duration> stageDurations = const {},
    String? batchId,
    DateTime? requestedAt,
  }) => DeployRunRecord(
    runId: '$projectName-${platform.name}-$startMinute',
    projectId: projectName,
    projectName: projectName,
    platform: platform,
    force: false,
    status: status,
    startedAt: eightPm.add(Duration(minutes: startMinute)),
    finishedAt: finishMinute == null
        ? null
        : eightPm.add(Duration(minutes: finishMinute)),
    stageDurations: stageDurations,
    batchId: batchId,
    requestedAt: requestedAt,
  );

  Map<String, Object?> ledgerRow({
    required String status,
    String? failedLog,
    String stageDurations = '',
  }) => {
    'id': 'run-1',
    'project_id': 'workouts',
    'project_name': 'workouts',
    'platform': 'ios',
    'force': 0,
    'status': status,
    'started_at': eightPm.millisecondsSinceEpoch,
    'finished_at': eightPm.millisecondsSinceEpoch,
    'exit_code': status == 'failed' ? 1 : 0,
    'stage_durations': stageDurations,
    'failed_log': failedLog,
  };

  group('grouping', () {
    test('a deploy starting ten minutes after the last one begins a batch', () {
      final batches = DeployBatch.newestFirst([
        run('weather', startMinute: 25, finishMinute: 26),
        run('health', startMinute: 14, finishMinute: 15),
        run('books', startMinute: 0, finishMinute: 5),
      ]);
      expect(batches.map((batch) => batch.appNames), [
        ['weather'],
        ['books', 'health'],
      ]);
    });

    test('a long deploy does not split its batch', () {
      final batches = DeployBatch.newestFirst([
        run('health', startMinute: 31, finishMinute: 32),
        run('books', startMinute: 0, finishMinute: 30),
      ]);
      expect(batches, hasLength(1));
    });

    test('a batch keeps its id while it grows', () {
      final first = run('books', startMinute: 0, finishMinute: 1);
      final second = run('health', startMinute: 2, finishMinute: 3);
      expect(
        DeployBatch.newestFirst([second, first]).single.id,
        DeployBatch.newestFirst([first]).single.id,
      );
    });

    test('a run interrupted without a result is left out', () {
      final batches = DeployBatch.newestFirst([
        run('health', startMinute: 2, finishMinute: 3),
        run('books', startMinute: 0, status: DeployJobStatus.queued),
      ]);
      expect(batches.single.appNames, ['health']);
      expect(batches.single.outcome, DeployOutcome.succeeded);
    });

    test('deploys asked for one at a time still batch by when they ran', () {
      final batches = DeployBatch.newestFirst([
        run('health', startMinute: 3, finishMinute: 5, requestedAt: eightPm),
        run('books', startMinute: 0, finishMinute: 2, requestedAt: eightPm),
      ]);
      expect(batches, hasLength(1));
    });

    test('a named batch holds its own runs whatever ran between them', () {
      final batches = DeployBatch.newestFirst([
        run('health', startMinute: 6, finishMinute: 8, batchId: 'fleet'),
        run('finances', startMinute: 3, finishMinute: 5, requestedAt: eightPm),
        run('books', startMinute: 0, finishMinute: 2, batchId: 'fleet'),
      ]);
      expect(batches.map((batch) => batch.runs.length), [2, 1]);
    });

    test('no runs, no batches', () {
      expect(DeployBatch.newestFirst(const []), isEmpty);
    });
  });

  test('a failure got past by a retry is still told', () {
    final batch = DeployBatch.newestFirst([
      run('books', startMinute: 5, finishMinute: 7),
      run(
        'books',
        startMinute: 0,
        finishMinute: 2,
        status: DeployJobStatus.failed,
      ),
    ]).single;
    expect(batch.verdict, 'Deploy succeeded');
    expect(batch.shortVerdict, '1 · 1 retried');
    expect(batch.retriedRuns.single.runId, 'books-ios-0');
    expect(batch.onlyProject('health'), isNull);
  });

  group('verdict', () {
    String verdictOf(List<DeployRunRecord> runsNewestFirst) =>
        DeployBatch.newestFirst(runsNewestFirst).single.verdict;

    final succeeded = run('books', startMinute: 0, finishMinute: 1);
    final failed = run(
      'health',
      startMinute: 2,
      finishMinute: 3,
      status: DeployJobStatus.failed,
    );

    test('counts failures against every deploy', () {
      expect(verdictOf([succeeded]), 'Deploy succeeded');
      expect(verdictOf([failed]), 'Deploy failed');
      expect(verdictOf([failed, succeeded]), '1 of 2 deploys failed');
    });

    test('a failure done again successfully no longer counts', () {
      final doneAgain = run('health', startMinute: 5, finishMinute: 6);
      final batch = DeployBatch.newestFirst([doneAgain, failed, succeeded])
          .single;
      expect(batch.verdict, 'Both deploys succeeded');
      expect(batch.failedRuns, isEmpty);
    });

    test('a cancel is not a failure', () {
      final cancelled = run(
        'health',
        startMinute: 2,
        finishMinute: 3,
        status: DeployJobStatus.cancelled,
      );
      expect(verdictOf([cancelled]), 'Deploy cancelled');
      expect(DeployBatch.newestFirst([cancelled]).single.failedRuns, isEmpty);
    });

    test('an unfinished newest run is still deploying', () {
      final ongoing = run(
        'workouts',
        startMinute: 4,
        status: DeployJobStatus.running,
      );
      expect(verdictOf([ongoing]), 'Deploying workouts');
      expect(verdictOf([ongoing, succeeded]), '1 done, deploying workouts');
      expect(
        verdictOf([ongoing, failed, succeeded]),
        '1 failed, deploying workouts',
      );
    });

    test('nothing changed in any app', () {
      final unchanged = run(
        'books',
        startMinute: 0,
        finishMinute: 0,
        stageDurations: const {'checking': Duration(milliseconds: 120)},
      );
      expect(verdictOf([unchanged]), 'Nothing to deploy');
    });
  });

  test('viant_ios and viant_macos share one app row', () {
    final batch = DeployBatch.newestFirst([
      run(
        'viant_macos',
        platform: DeployPlatform.macos,
        startMinute: 2,
        finishMinute: 3,
      ),
      run('viant_ios', startMinute: 0, finishMinute: 1),
    ]).single;
    expect(batch.appNames, ['viant']);
    expect(batch.latestRuns, hasLength(2));
  });

  group('a ledger row', () {
    test('whose build finished but not its install failed to install', () {
      final failure = DeployRunRecord.fromLedgerRow(
        ledgerRow(
          status: 'failed',
          stageDurations: '{"checking":1,"resolving":0,"building":68405}',
          failedLog:
              'Installing on iPhone...\nNo physical iPhone connected\n\n'
              '✗ Deploy failed (exit 1)\n',
        ),
      ).failure!;
      expect(failure.step, DeployFailureStep.install);
      expect(failure.reason, 'No physical iPhone connected');
    });

    test('whose build failed gives the error without its tool prefix', () {
      final failure = DeployRunRecord.fromLedgerRow(
        ledgerRow(
          status: 'failed',
          stageDurations: '{"checking":1,"resolving":0}',
          failedLog:
              'Uncategorized (Xcode): xcodebuild encountered an error (74)\n'
              'Encountered error while building for device.\n\nXcode reported:\n'
              'xcodebuild: error: Could not resolve package dependencies:\n'
              'Command failed: flutter build ios\n\n✗ Deploy failed (exit 1)\n',
        ),
      ).failure!;
      expect(failure.step, DeployFailureStep.build);
      expect(failure.reason, 'Could not resolve package dependencies');
    });

    test('whose reinstall of an existing build failed names the cause', () {
      final failure = DeployRunRecord.fromLedgerRow(
        ledgerRow(
          status: 'failed',
          stageDurations: '{}',
          failedLog:
              'Installing existing build on iPhone...\n'
              '── Install attempt 1 ──\n'
              'ERROR: The connection was interrupted.\n'
              '✗ Install attempt 1 failed (exit 1); retrying in 3s\n'
              '── Install attempt 2 ──\n'
              'Install failed\n\n✗ Deploy failed (exit 1)\n',
        ),
      ).failure!;
      expect(failure.step, DeployFailureStep.install);
      expect(failure.reason, 'The connection was interrupted');
    });

    test('with an empty log says no reason is known', () {
      final failure = DeployRunRecord.fromLedgerRow(
        ledgerRow(status: 'failed', failedLog: ''),
      ).failure!;
      expect(failure.reason, DeployFailure.reasonMissing);
    });

    test('recorded as failed but ending in a cancel is cancelled', () {
      final record = DeployRunRecord.fromLedgerRow(
        ledgerRow(
          status: 'failed',
          failedLog: 'Building macOS application...\n\n✗ Deploy cancelled\n',
        ),
      );
      expect(record.outcome, DeployOutcome.cancelled);
      expect(record.failure, isNull);
    });
  });

  test('outcome and failure survive the trip to the phone', () {
    final sent = DeployRunRecord.fromLedgerRow(
      ledgerRow(status: 'failed', failedLog: 'No target device found\n'),
    );
    final received = DeployRunRecord.fromJson(
      jsonDecode(jsonEncode(sent.toJson())) as Map<String, dynamic>,
    );
    expect(received.outcome, DeployOutcome.failed);
    expect(received.failure!.reason, 'No target device found');

    final Map<String, dynamic> fromOlderDaemon = sent.toJson()
      ..remove('failure');
    expect(
      DeployRunRecord.fromJson(fromOlderDaemon).outcome,
      DeployOutcome.failed,
    );
  });
}
