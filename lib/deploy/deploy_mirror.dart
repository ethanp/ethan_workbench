import 'dart:async';
import 'dart:convert';

import '../workbench_state/workbench_state_folder.dart';
import 'deploy_install_retry.dart';
import 'deploy_job.dart';
import 'deploy_log_error_summary.dart';

/// Mirrors the live/last-failed deploy log into [WorkbenchStateFolder] to be
/// read from disk.
///
/// Prefer [lastFailedLogFileName] when debugging a finished failure.
abstract final class DeployMirror() {
  static const logFileName = 'current_deploy.log';
  static const statusFileName = 'current_deploy_status.json';
  static const lastFailedLogFileName = 'last_failed_deploy.log';
  static const lastFailedStatusFileName = 'last_failed_deploy_status.json';

  /// Output of the most recent install attempt that failed and was retried,
  /// kept even when the retry worked (the deploy log is overwritten by the
  /// next deploy).
  static const lastInstallRetryLogFileName = 'last_install_retry.log';

  static const _statusCoalesce = Duration(milliseconds: 150);

  static Timer? _statusDebounce;
  static DeployJob? _pendingJob;
  static String? _pendingProjectPath;
  static var _statusGeneration = 0;

  /// Test hook — drops a pending status write.
  static void resetForTest() {
    _statusDebounce?.cancel();
    _statusDebounce = null;
    _pendingJob = null;
    _pendingProjectPath = null;
    _statusGeneration = 0;
  }

  /// Clear live log and write the starting status for a new deploy.
  static Future<void> beginJob(DeployJob job, {String? projectPath}) async {
    _beginStatusGeneration();
    // Both are asked for before either is awaited, as in every method here:
    // a write asked for later goes where the state folder is by then.
    await Future.wait([
      WorkbenchStateFolder.write(logFileName, ''),
      writeStatus(job, projectPath: projectPath),
    ]);
  }

  static Future<void> appendLog(String chunk) async {
    if (chunk.isEmpty) return;
    await WorkbenchStateFolder.write(logFileName, chunk, append: true);
  }

  /// Status sidecar (no full log — see [logFileName]).
  ///
  /// Coalesces a burst of log lines into one write. Further lines update the
  /// pending job but do not postpone that write, so a busy build still
  /// publishes status. A newer generation drops a write that resumed late.
  static void scheduleStatus(DeployJob job, {String? projectPath}) {
    _pendingJob = job;
    _pendingProjectPath = projectPath;
    if (_statusDebounce?.isActive ?? false) return;
    final generation = _statusGeneration;
    _statusDebounce = Timer(_statusCoalesce, () {
      _statusDebounce = null;
      final pending = _pendingJob;
      final pendingPath = _pendingProjectPath;
      if (pending == null || generation != _statusGeneration) return;
      unawaited(
        writeStatus(pending, projectPath: pendingPath, generation: generation),
      );
    });
  }

  static Future<void> writeStatus(
    DeployJob job, {
    String? projectPath,
    int? generation,
  }) async {
    if (generation != null && generation != _statusGeneration) return;
    await WorkbenchStateFolder.write(
      statusFileName,
      const JsonEncoder.withIndent('  ')
          .convert(_statusPayload(job, projectPath: projectPath)),
    );
  }

  /// Rewrite the live log from an in-memory job (e.g. after reclaim).
  static Future<void> seedJob(DeployJob job, {String? projectPath}) async {
    _beginStatusGeneration();
    await Future.wait([
      WorkbenchStateFolder.write(logFileName, job.log),
      writeStatus(job, projectPath: projectPath),
    ]);
  }

  /// Flush status and, on failure, write the job's full in-memory log to the
  /// stable last-failed paths to open first. The in-memory log is
  /// authoritative; the live log file is not reused for this.
  static Future<void> finalize(DeployJob job, {String? projectPath}) async {
    _beginStatusGeneration();
    final List<Future<void>> writes = [
      writeStatus(job, projectPath: projectPath),
      _writeInstallRetryLog(job),
    ];
    if (job.status == DeployJobStatus.failed) {
      final failedStatus = const JsonEncoder.withIndent('  ').convert(
        _statusPayload(
          job,
          projectPath: projectPath,
          logFileOverride: lastFailedLogFileName,
        ),
      );
      writes.addAll([
        WorkbenchStateFolder.write(lastFailedLogFileName, job.log),
        WorkbenchStateFolder.write(lastFailedStatusFileName, failedStatus),
      ]);
    }
    await Future.wait(writes);
  }

  static Future<void> _writeInstallRetryLog(DeployJob job) async {
    final retries = DeployInstallRetry.allIn(job.log);
    if (retries.isEmpty) return;
    await WorkbenchStateFolder.write(
      lastInstallRetryLogFileName,
      '${job.projectName} (${job.platform.name}) at '
      '${DateTime.now().toIso8601String()}\n\n'
      '${DeployInstallRetry.asFileText(retries)}',
    );
  }

  static void _beginStatusGeneration() {
    _statusGeneration += 1;
    _statusDebounce?.cancel();
    _statusDebounce = null;
    _pendingJob = null;
    _pendingProjectPath = null;
  }

  static Map<String, Object?> _statusPayload(
    DeployJob job, {
    String? projectPath,
    String? logFileOverride,
  }) {
    final failureHint = job.status == DeployJobStatus.failed
        ? DeployLogErrorSummary.failureHint(job.log)
        : null;
    final errorTail = job.status == DeployJobStatus.failed
        ? DeployLogErrorSummary.errorTail(job.log)
        : null;
    final installRetries = DeployInstallRetry.allIn(job.log);
    return {
      'kind': 'deploy',
      'updatedAt': DateTime.now().toIso8601String(),
      'jobId': job.jobId,
      'projectId': job.projectId,
      'projectName': job.projectName,
      'projectPath': ?projectPath,
      'platform': job.platform.name,
      'force': job.force,
      'deploy': ?job.deploy?.toJson(),
      'status': job.status.name,
      'exitCode': job.exitCode,
      'createdAt': job.createdAt.toIso8601String(),
      'startedAt': job.startedAt?.toIso8601String(),
      'finishedAt': job.finishedAt?.toIso8601String(),
      'logFile': logFileOverride ?? logFileName,
      'logLength': job.log.length,
      'lastFailedLogFile': lastFailedLogFileName,
      'lastFailedStatusFile': lastFailedStatusFileName,
      'failureHint': ?failureHint,
      if (installRetries.isNotEmpty)
        'installRetry': {
          'failedAttempt': installRetries.first.failedAttempt,
          'reason': installRetries.first.reason,
          'logFile': lastInstallRetryLogFileName,
        },
      if (errorTail != null && errorTail.isNotEmpty) 'errorTail': errorTail,
      'howToDebug':
          'For a failed deploy, read $lastFailedLogFileName (or errorTail / '
          'failureHint in $lastFailedStatusFileName) before the full log. '
          'While a deploy is running, use $logFileName.',
    };
  }
}
