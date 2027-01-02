import 'dart:convert';

import 'package:ethan_sync/powersync_upsert.dart';
import 'package:ethan_utils/headless.dart';

import '../deploy/deploy_checklist.dart';
import '../deploy/deploy_job.dart';
import '../deploy/deploy_queue_wait.dart';
import '../deploy/deploy_run_record.dart';
import 'deploy_history.dart';

/// [DeployHistory] and the only writer of it.
class DeployLedger(super.deployTables) extends DeployHistory {
  /// Keep synced logs bounded — agents should prefer the on-disk mirror.
  static const maxSyncedLogChars = 150000;

  Future<void> recordRunStarted(DeployJob job) => _writeRun(job);

  /// Debounced mid-run upsert of status + log (avoids line-by-line sync).
  Future<void> flushRunProgress(DeployJob job) => _writeRun(job);

  Future<void> _writeRun(
    DeployJob job, {
    DateTime? finishedAt,
    String? sourceHash,
  }) => deployTables.upsert('deploy_runs', {
    'id': job.jobId,
    'project_id': job.projectId,
    'project_name': job.projectName,
    'platform': job.platform.name,
    'force': job.force ? 1 : 0,
    'status': job.status.name,
    'source_hash': sourceHash,
    'started_at': job.runStartedAt.millisecondsSinceEpoch,
    'finished_at': (finishedAt ?? job.finishedAt)?.millisecondsSinceEpoch,
    'exit_code': job.exitCode,
    'log': truncatedLog(job.log),
    'stage_durations': DeployRunRecord.stageDurationsToJson(job.stageDurations),
    'requested_by': job.requestedBy,
    'batch_id': job.asDeploy.batchId,
    'queue_wait': jsonEncode({
      'background': job.isBackground,
      for (final cause in DeployWaitCause.values)
        '${cause.name}Ms': job.queueWait.waitedOn(cause).inMilliseconds,
    }),
    'requested_at': job.createdAt.millisecondsSinceEpoch,
    'dispatched_at': job.dispatchedAt?.millisecondsSinceEpoch,
    'checklist': jsonEncode(job.checklist.mapL((item) => item.toJson())),
    'changes': job.changes == null ? null : jsonEncode(job.changes!.toJson()),
  });

  Future<void> recordRunFinished(DeployJob job, {String? sourceHash}) async {
    final finishedAt = job.finishedAt ?? DateTime.now();
    await _writeRun(job, finishedAt: finishedAt, sourceHash: sourceHash);

    final stateId = '${job.projectId}:${job.platform.name}';
    final previous = await deployTables.getOptional(
      'SELECT last_deployed_at, source_hash FROM deploy_state WHERE id = ?',
      [stateId],
    );
    final skipped = job.checklist.any(
      (item) => item.status == DeployChecklistItemStatus.skipped,
    );
    final lastDeployedAt = job.status == DeployJobStatus.succeeded && !skipped
        ? finishedAt.millisecondsSinceEpoch
        : previous?['last_deployed_at'] as int?;

    await deployTables.upsert('deploy_state', {
      'id': stateId,
      'project_id': job.projectId,
      'platform': job.platform.name,
      'source_hash': sourceHash ?? previous?['source_hash'],
      'last_status': job.status.name,
      'last_deployed_at': lastDeployedAt,
      'last_run_id': job.jobId,
    });
  }

  static String truncatedLog(String log) {
    if (log.length <= maxSyncedLogChars) return log;
    return '…(truncated)\n${log.substring(log.length - maxSyncedLogChars)}';
  }
}
