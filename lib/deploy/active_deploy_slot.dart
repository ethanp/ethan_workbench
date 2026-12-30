import 'dart:async';
import 'dart:io';

import 'package:ethan_utils/ethan_utils.dart';

import '../agents/changes_since_install.dart';
import '../build/build_lock_key.dart';
import '../build/build_locks.dart';
import '../projects/workbench_project.dart';
import '../run/os_process_tree.dart';
import 'active_deploy_completion.dart';
import 'deploy_checklist.dart';
import 'deploy_console.dart';
import 'deploy_job.dart';
import 'deploy_platform.dart';
import 'deploy_log_file_follow.dart';
import 'deploy_session_persistence.dart';
import 'deployed_changes.dart';
import 'earlier_deploys.dart';
import 'ruby_deploy_executor.dart';

const _log = ELogger('ActiveDeploySlot');

/// One active deploy run: start, reclaim, checkpoint.
///
/// Terminal finish / fail / promote lives in [ActiveDeployCompletion].
/// Live log tail uses [DeployLogFileFollow].
class ActiveDeploySlot({
  required final String deployRbPath,
  required final DeployScriptRunner _scriptRunner,
  required final DeployConsole _console,
  required final void Function(DeployJob job) onJobUpdated,
  required final Future<void> Function() onPromoteNext,
  required final BuildLocks _buildLocks,
  final DeploySessionPersistence? _persistence,
  final bool lockWholeProject = false,
  final Future<bool> Function(int pid)? _isPidAlive,
  final ChangesSinceInstall? _changesSinceInstall,

  /// Null while there is no ledger to read them from.
  required final Future<EarlierDeploys?> Function(DeployJob job) _deploysBefore,
}) {
  /// Reading what is new takes under a second or two; a deploy is never held
  /// up for it longer than this.
  static const _readingChangesLimit = Duration(seconds: 15);

  final _pidWatch = PidLivenessWatch();
  late final ActiveDeployCompletion _completion = ActiveDeployCompletion(
    console: _console,
    stopLogFollow: _stopLogFollow,
    clearSession: clearSession,
    onPromoteNext: onPromoteNext,
  );

  final List<BuildClaim> _buildClaims = [];
  bool get usesBuildWorker => _buildClaims.isNotEmpty || _exitCodePath == null;
  int? _pid;
  String? _projectPath;
  bool _cancelRequested = false;
  Future<void> Function()? _cancelOngoing;
  Completer<void>? _runSettled;
  String? _exitCodePath;
  String? _logPath;
  DeployLogFileFollow? _logFollow;

  DeployJob? get job => _console.job;
  String? get projectPath => _projectPath ?? _console.projectPath;
  int? get pid => _pid;
  String? get exitCodePath => _exitCodePath;
  String? get logPath => _logPath;

  bool get hasActiveRunner {
    final active = job;
    return active != null && active.status.isActiveRunner;
  }

  /// Start the ruby deploy for [job].
  Future<void> start(DeployJob job, WorkbenchProject project) async {
    _cancelRequested = false;
    _cancelOngoing = null;
    final settled = Completer<void>();
    _runSettled = settled;
    try {
      await _runUntilExit(job, project);
    } finally {
      if (!settled.isCompleted) settled.complete();
    }
  }

  Future<void> _runUntilExit(DeployJob job, WorkbenchProject project) async {
    _projectPath = project.path;
    if (!await _waitForBuildLock(job)) {
      await _finishCancelled(project.path);
      return;
    }
    final startedAt = DateTime.now();
    _console.updateStatusWithoutNewLog(
      job.copyWith(
        status: DeployJobStatus.running,
        startedAt: startedAt,
        checklist: DeployChecklist.activateFirst(job.checklist, at: startedAt),
      ),
    );
    unawaited(checkpoint());
    _appendLaunchBanner(job, project);
    await _noteWhatIsNew(job, project);

    final persistence = _persistence;
    final exitCodePath = persistence == null
        ? null
        : await persistence.exitCodePathFor(job.jobId);
    final logPath = persistence == null
        ? null
        : await persistence.logPathFor(job.jobId);
    _exitCodePath = exitCodePath;
    _logPath = logPath;
    if (_cancelRequested) {
      await _finishCancelled(project.path);
      return;
    }

    await _runScript(
      job: job,
      projectPath: project.path,
      exitCodePath: exitCodePath,
      logPath: logPath,
    );
  }

  /// Before the build, which may read the source any time after this. A deploy
  /// goes on without it when it cannot be told.
  Future<void> _noteWhatIsNew(DeployJob job, WorkbenchProject project) async {
    final ChangesSinceInstall? changesSinceInstall = _changesSinceInstall;
    if (changesSinceInstall == null) return;
    try {
      final EarlierDeploys? earlierDeploys = await _deploysBefore(job);
      if (earlierDeploys == null) return;
      final changeLines = <String>[];
      final DeployedChanges? changes = await changesSinceInstall
          .read(
            job,
            project: project,
            earlierDeploys: earlierDeploys,
            listFile: changeLines.add,
          )
          .timeout(_readingChangesLimit);
      if (changeLines.isNotEmpty) {
        _console.append('${changeLines.join('\n')}\n\n');
      }
      final DeployJob? running = _console.job;
      if (changes == null || running?.jobId != job.jobId) return;
      _console.updateStatusWithoutNewLog(running!.copyWith(changes: changes));
    } catch (error, stackTrace) {
      _log.warn('Could not tell what is new', error, stackTrace);
      _console.append('Could not tell what is new in this version: $error\n\n');
    }
  }

  /// Takes the project's build lock for [job], held until the deploy ends.
  /// The job stays queued while another build holds it. False when the
  /// deploy was cancelled while waiting.
  void _claimBuildLocks(DeployJob job) {
    final platforms = lockWholeProject ? DeployPlatform.values : [job.platform];
    for (final platform in platforms) {
      _buildClaims.add(
        _buildLocks.request(
          key: BuildLockKey(projectId: job.projectId, platform: platform),
          purpose: BuildPurpose.deploy,
          requestedBy: job.requestedBy,
        ),
      );
    }
  }

  Future<bool> _waitForBuildLock(DeployJob job) async {
    _claimBuildLocks(job);
    for (final claim in _buildClaims.toList()) {
      if (claim.isHeld) continue;
      _console.append(_buildLocks.waitingNotice(claim));
      if (!await claim.waitUntilHeld()) return false;
      _console.append('Build lock acquired.\n');
    }
    return !_cancelRequested;
  }

  void _releaseBuildLocks() {
    for (final claim in _buildClaims) {
      claim.release();
    }
    _buildClaims.clear();
  }

  void _releaseForStagedInstall(DeployJob job) {
    if (_buildClaims.isEmpty) return;
    final directory = _scriptRunner.stagedArtifactDirectory(
      _exitCodePath,
      job.asDeploy,
    );
    if (directory == null) return;
    final installing =
        _console.job?.checklist.any(
          (item) => item.id == 'installing' && item.startedAt != null,
        ) ??
        false;
    if (installing && File('$directory/artifact.json').existsSync()) {
      _releaseBuildLocks();
    }
  }

  Future<void> _runScript({
    required DeployJob job,
    required String projectPath,
    required String? exitCodePath,
    required String? logPath,
  }) async {
    try {
      final exitCode = await _scriptRunner.runDeploy(
        deployRbPath: deployRbPath,
        projectPath: projectPath,
        platform: job.platform,
        force: job.force,
        deploy: job.asDeploy,
        onOutput: (chunk) {
          _console.append(chunk);
          _releaseForStagedInstall(job);
        },
        exitCodePath: exitCodePath,
        logPath: logPath,
        onStarted: (pid) {
          _pid = pid;
          unawaited(checkpoint());
        },
        armCancel: _armCancel,
      );
      await _completion.finish(
        exitCode: exitCode,
        projectPath: projectPath,
        cancelled: _cancelRequested,
      );
    } catch (error, stackTrace) {
      if (_cancelRequested) {
        await _finishCancelled(projectPath);
        return;
      }
      _console.flush();
      _console.append('\n✗ Deploy crashed: $error\n$stackTrace\n');
      await _completion.finish(exitCode: -1, projectPath: projectPath);
    }
  }

  void _appendLaunchBanner(DeployJob job, WorkbenchProject project) {
    _console.append(
      'Starting ${job.platform.label} deploy for ${project.name}\n'
      'cwd: ${project.path}\n'
      'ruby $deployRbPath ${job.platform.scriptArgument}'
      '${job.force ? ' --force' : ''}'
      '${job.asDeploy.install.scriptSuffix}\n\n',
    );
  }

  Future<void> _finishCancelled(String projectPath) {
    return _completion.finish(
      exitCode: 130,
      projectPath: projectPath,
      cancelled: true,
    );
  }

  /// Adopt a process still running after workbench restart; resume log follow.
  Future<void> adoptReclaimed({
    required DeployJob job,
    required String projectPath,
    required String exitCodePath,
    required int pid,
    String? logPath,
  }) async {
    _projectPath = projectPath;
    _exitCodePath = exitCodePath;
    _logPath = logPath;
    _pid = pid;
    _claimBuildLocks(job);

    final mergedLog = await _logMergedFromDisk(job.log, logPath);
    final reclaimed = job.copyWith(
      status: DeployJobStatus.running,
      log:
          '$mergedLog\n'
          'Reclaimed deploy after workbench restart (pid $pid). '
          'Resuming live log…\n',
    );
    _console.seed(reclaimed, projectPath: projectPath);
    _releaseForStagedInstall(reclaimed);
    unawaited(checkpoint());
    await _startLogFollow(logPath);
    _pidWatch.watch(pid, onDead: () => _finishDeployForDeadPid(pid));
  }

  /// Process already exited when reclaiming after restart.
  Future<void> finishAfterRestartExit({
    required DeployJob job,
    required String projectPath,
    required int exitCode,
    String? logPath,
  }) async {
    _projectPath = projectPath;
    _logPath = logPath;
    final mergedLog = await _logMergedFromDisk(job.log, logPath);
    final resumed = job.copyWith(
      status: DeployJobStatus.running,
      log:
          '$mergedLog\n'
          'Workbench restarted after deploy process exited.\n',
    );
    _console.updateStatusWithoutNewLog(resumed);
    onJobUpdated(resumed);
    await _completion.finish(exitCode: exitCode, projectPath: projectPath);
  }

  Future<void> failInterrupted({
    required DeployJob job,
    required String projectPath,
    required String message,
  }) async {
    _projectPath = projectPath;
    await _completion.failInterrupted(
      job: job,
      projectPath: projectPath,
      message: message,
    );
  }

  Future<void> checkpoint() async {
    final persistence = _persistence;
    final activeJob = job;
    final projectPath = _projectPath;
    final exitCodePath = _exitCodePath;
    if (persistence == null ||
        activeJob == null ||
        activeJob.status.isTerminal ||
        projectPath == null ||
        exitCodePath == null) {
      return;
    }
    await persistence.write(
      DeploySessionRecord(
        activeJob: _jobForPersistence(activeJob),
        projectPath: projectPath,
        exitCodePath: exitCodePath,
        logPath: _logPath,
        pid: _pid,
      ),
    );
  }

  Future<void> clearSession() async {
    _releaseBuildLocks();
    _pidWatch.cancel();
    await _stopLogFollow();
    final exitCodePath = _exitCodePath;
    final logPath = _logPath;
    _pid = null;
    _exitCodePath = null;
    _logPath = null;
    final persistence = _persistence;
    if (persistence == null) return;
    await persistence.clear(exitCodePath: exitCodePath, logPath: logPath);
  }

  /// Stops the active deploy if present and matching [expectedJobId], if set.
  ///
  /// The next waiting job still promotes, the same as a failed run.
  Future<bool> cancelOngoing({String? expectedJobId}) async {
    final active = job;
    if (active == null || !active.status.isActiveRunner) return false;
    final jobId = active.jobId;
    if (expectedJobId != null && jobId != expectedJobId) return false;
    final settled = _runSettled;
    _cancelRequested = true;
    for (final claim in _buildClaims.where((claim) => !claim.isHeld)) {
      claim.release();
    }
    final cancelRun = _cancelOngoing;
    if (cancelRun != null) {
      await cancelRun();
      await settled?.future;
      return true;
    }
    final pid = _pid;
    if (pid == null) {
      await settled?.future;
      return true;
    }
    _pidWatch.cancel();
    await pid.asOsProcessTree.killTillExit();
    final projectPath = this.projectPath;
    if (job?.jobId != jobId || !hasActiveRunner || projectPath == null) {
      return true;
    }
    await _completion.finish(
      exitCode: 130,
      projectPath: projectPath,
      cancelled: true,
    );
    return true;
  }

  void _armCancel(Future<void> Function() cancel) {
    _cancelOngoing = cancel;
    if (_cancelRequested) unawaited(cancel());
  }

  void clearProcessHandles() {
    _cancelOngoing = null;
    _pid = null;
    _exitCodePath = null;
    _logPath = null;
    _projectPath = null;
  }

  Future<bool> pidIsAlive(int pid) {
    final override = _isPidAlive;
    if (override != null) return override(pid);
    return pid.asOsProcessTree.isAlive;
  }

  Future<int?> readExitCode(String exitCodePath) async {
    final exitFile = File(exitCodePath);
    if (!await exitFile.exists()) return null;
    return int.tryParse((await exitFile.readAsString()).trim());
  }

  Future<void> dispose() async {
    _releaseBuildLocks();
    _pidWatch.cancel();
    await _stopLogFollow();
  }

  Future<void> _startLogFollow(String? logPath) async {
    await _stopLogFollow();
    if (logPath == null) return;
    final logFile = File(logPath);
    final startOffset = await logFile.exists() ? await logFile.length() : 0;
    final follow = DeployLogFileFollow(
      logPath: logPath,
      onChunk: (chunk) {
        _console.append(chunk);
        final active = job;
        if (active != null) _releaseForStagedInstall(active);
      },
      startOffset: startOffset,
    );
    _logFollow = follow;
    await follow.start();
  }

  Future<void> _stopLogFollow() async {
    final follow = _logFollow;
    _logFollow = null;
    await follow?.stop();
  }

  Future<void> _finishDeployForDeadPid(int pid) async {
    if (_pid != pid) return;
    final projectPath = _projectPath;
    final exitCodePath = _exitCodePath;
    if (projectPath == null) return;
    await _stopLogFollow();
    final exitCode = exitCodePath == null
        ? -1
        : await readExitCode(exitCodePath) ?? -1;
    await _completion.finish(exitCode: exitCode, projectPath: projectPath);
  }

  Future<String> _logMergedFromDisk(String existingLog, String? logPath) async {
    if (logPath == null) return existingLog;
    final logFile = File(logPath);
    if (!await logFile.exists()) return existingLog;
    return mergeDeployLogWithFile(existingLog, await logFile.readAsString());
  }

  DeployJob _jobForPersistence(DeployJob job) {
    const maxLogChars = 100000;
    if (job.log.length <= maxLogChars) return job;
    return job.copyWith(
      log: '…(truncated)\n${job.log.substring(job.log.length - maxLogChars)}',
    );
  }
}
