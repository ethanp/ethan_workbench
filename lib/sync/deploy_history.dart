import 'package:ethan_utils/headless.dart';
import 'package:powersync_core/sqlite_async.dart';

import '../build/build_requester.dart';
import '../deploy/deploy.dart';
import '../deploy/deploy_job.dart';
import '../deploy/deploy_platform.dart';
import '../deploy/deploy_run_record.dart';
import '../deploy/earlier_deploys.dart';
import '../version_skew/known_names.dart';

/// Past deploys and their logs, as the synced tables hold them. Only reads: the
/// Mac's daemon writes them as a [DeployLedger], and the phone has a copy.
class const DeployHistory(final SqliteConnection deployTables) {
  /// How much of a failed run's log is read for its reason. The reason is near
  /// the end, and history is polled.
  static const _failedLogTailChars = 20000;

  /// One page of deploy runs, newest first: the newest of all, or of those
  /// that started before [startedBefore]. Only one deploy runs at a time, so
  /// no two share a start time and paging by it skips none.
  Future<List<DeployRunRecord>> listHistoryPage({
    DateTime? startedBefore,
  }) async {
    final deployRunRows = await deployTables.getAll(
      'SELECT id, project_id, project_name, platform, force, status, '
      'started_at, finished_at, exit_code, stage_durations, '
      'requested_by, changes, batch_id, requested_at, dispatched_at, checklist, '
      "CASE WHEN status = 'failed' "
      'THEN substr(log, -$_failedLogTailChars) END AS failed_log '
      'FROM deploy_runs '
      '${startedBefore == null ? '' : 'WHERE started_at < ? '}'
      'ORDER BY started_at DESC LIMIT ?',
      [?startedBefore?.millisecondsSinceEpoch, DeployRunRecord.historyPageSize],
    );
    return deployRunRows.readEach(DeployRunRecord.fromLedgerRow);
  }

  /// Every run that ended after [since], oldest first, and those with no end
  /// recorded that began after it. They carry no checklist, stages or changes.
  Future<List<DeployRunRecord>> runsEndedAfter(DateTime since) async {
    final deployRunRows = await deployTables.getAll(
      'SELECT id, project_id, project_name, platform, force, status, '
      'started_at, finished_at, requested_by, requested_at, '
      "CASE WHEN status = 'failed' "
      'THEN substr(log, -$_cancelLineTailChars) END AS failed_log '
      'FROM deploy_runs WHERE COALESCE(finished_at, started_at) > ? '
      'ORDER BY started_at',
      [since.millisecondsSinceEpoch],
    );
    return deployRunRows.readEach(DeployRunRecord.fromLedgerRow);
  }

  /// Enough to tell a cancelled run from a failed one.
  static const _cancelLineTailChars = 200;

  Future<DateTime?> firstRunStart() async => DeployRunRecord.optionalTimestamp(
    (await deployTables.get(
      'SELECT MIN(started_at) AS first_start FROM deploy_runs',
    ))['first_start'],
  );

  /// Finished (or mid-run) job with persisted log, for history / HTTP fetch.
  Future<DeployJob?> fetchJob(String jobId) async {
    final row = await deployTables.getOptional(
      'SELECT id, project_id, project_name, platform, force, status, '
      'started_at, finished_at, exit_code, log, requested_by, changes, '
      'batch_id, requested_at, dispatched_at, checklist '
      'FROM deploy_runs WHERE id = ?',
      [jobId],
    );
    if (row == null) return null;
    final finishedMillis = row['finished_at'] as int?;
    return DeployJob(
      jobId: row['id'] as String,
      projectId: row['project_id'] as String,
      projectName: row['project_name'] as String,
      platform: DeployPlatform.values.named(row['platform']),
      force: (row['force'] as int? ?? 0) != 0,
      status: DeployRunRecord.statusFromLedger(
        row['status'] as String,
        log: row.stringOrEmpty('log'),
      ),
      log: row.stringOrEmpty('log'),
      deploy: row['batch_id'] == null
          ? null
          : Deploy.full(
              platform: DeployPlatform.values.named(row['platform']),
              force: (row['force'] as int? ?? 0) != 0,
              batchId: row['batch_id'] as String,
            ),
      checklist: DeployRunRecord.checklistFromLedger(
        row['checklist'] as String?,
      ),
      dispatchedAt: DeployRunRecord.optionalTimestamp(row['dispatched_at']),
      createdAt:
          DeployRunRecord.optionalTimestamp(row['requested_at']) ??
          DateTime.fromMillisecondsSinceEpoch(row['started_at'] as int),
      startedAt: DateTime.fromMillisecondsSinceEpoch(row['started_at'] as int),
      finishedAt: finishedMillis == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(finishedMillis),
      exitCode: row['exit_code'] as int?,
      requestedBy: BuildRequester.fromHeader(row['requested_by'] as String?),
      changes: DeployRunRecord.changesFromLedger(row['changes'] as String?),
    );
  }

  /// Enough to reach the last install past a run of failures.
  static const _earlierDeploysRead = 100;

  /// What went to [job]'s app and platform before it.
  Future<EarlierDeploys> deploysBefore(DeployJob job) async {
    final deployRunRows = await deployTables.getAll(
      'SELECT id, project_id, project_name, platform, force, status, '
      'started_at, finished_at, exit_code, stage_durations, '
      'requested_by, changes, NULL AS failed_log '
      'FROM deploy_runs WHERE project_id = ? AND platform = ? AND id != ? '
      'ORDER BY started_at DESC LIMIT ?',
      [job.projectId, job.platform.name, job.jobId, _earlierDeploysRead],
    );
    return EarlierDeploys(
      runs: deployRunRows.readEach(DeployRunRecord.fromLedgerRow),
    );
  }

  /// Latest successful deploy times keyed by platform, for one project.
  Future<Map<DeployPlatform, DateTime?>> lastDeployedAtFor(
    String projectId,
  ) async {
    final deployStateRows = await deployTables.getAll(
      'SELECT platform, last_deployed_at FROM deploy_state '
      'WHERE project_id = ? AND last_deployed_at IS NOT NULL',
      [projectId],
    );
    return {
      for (final row in deployStateRows)
        ?DeployPlatform.values.namedOrNull(row['platform']):
            DateTime.fromMillisecondsSinceEpoch(row['last_deployed_at'] as int),
    };
  }

  /// The platforms where a deploy of the project failed and none has
  /// succeeded since. A cancelled deploy settles nothing.
  Future<Set<DeployPlatform>> failedPlatformsFor(String projectId) async {
    // SQLite takes `status` from the row that holds the MAX.
    final newestResultRows = await deployTables.getAll(
      'SELECT platform, status, MAX(started_at) FROM deploy_runs '
      "WHERE project_id = ? AND status IN ('succeeded', 'failed') "
      'GROUP BY platform',
      [projectId],
    );
    return {
      for (final row in newestResultRows)
        if (row['status'] == DeployJobStatus.failed.name)
          ?DeployPlatform.values.namedOrNull(row['platform']),
    };
  }
}
