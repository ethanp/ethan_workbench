import 'dart:async';
import 'dart:io';

import 'package:ethan_utils/ethan_utils.dart';

import '../agents/agent_work.dart';
import '../agents/changes_since_install.dart';
import '../agents/deploy_holds.dart';
import '../build/build_locks.dart';
import '../build/build_requester.dart';
import '../projects/source_changes_progress.dart';
import '../projects/workbench_project.dart';
import '../sync/deploy_ledger.dart';
import 'active_deploy_slot.dart';
import 'deploy.dart';
import 'deploy_console.dart';
import 'deploy_errors.dart';
import 'deploy_job.dart';
import 'deploy_run_record.dart';
import 'deploy_session_persistence.dart';
import 'deploy_wait_queue.dart';
import 'ruby_deploy_executor.dart';
import 'workbench_project_directory.dart';

const _log = ELogger('DeployPipeline');

/// Accepts, queues, and restores deploys and exposes live job state.
///
/// Collaborators own the deep work — wait queue, console/log, project directory,
/// and the active run slot.
class DeployPipeline {
  // Primary constructors cannot express this initializer list + body.
  // ignore: use_primary_constructors, unnecessary_type_name_in_constructor
  DeployPipeline({
    required List<String> flutterRoots,
    required this.deployRbPath,
    DeployScriptRunner? scriptRunner,
    DeploySessionPersistence? persistence,
    Future<bool> Function(int pid)? isPidAlive,
    DeployLedger? ledger,
    BuildLocks? buildLocks,
    Future<WorkbenchProject?> Function(String projectId)? resolveProject,
    this._deployScriptExists,
    ChangesSinceInstall? changesSinceInstall,
    this._deployHolds,
    this._holdRecheckInterval = const Duration(seconds: 10),
    this.onBecameIdle,
  }) : _projectDirectory = WorkbenchProjectDirectory(
         flutterRoots: flutterRoots,
         resolveProject: resolveProject,
       ),
       _jobUpdatedController = StreamController<DeployJob>.broadcast() {
    _console = DeployConsole(onJobUpdated: _emitJob);
    _waitQueue = DeployWaitQueue(onQueueChanged: _saveWaitQueue);
    _slot = ActiveDeploySlot(
      deployRbPath: deployRbPath,
      scriptRunner: scriptRunner ?? DeployScriptRunner(),
      console: _console,
      onJobUpdated: _emitJob,
      onPromoteNext: _beginNextAfterActiveEnded,
      buildLocks: buildLocks ?? BuildLocks(),
      persistence: persistence,
      isPidAlive: isPidAlive,
      changesSinceInstall: changesSinceInstall,
      deploysBefore: (job) async => await _ledger?.deploysBefore(job),
    );
    _persistence = persistence;
    if (ledger != null) attachLedger(ledger);
  }

  final String deployRbPath;
  final Future<bool> Function()? _deployScriptExists;
  final void Function()? onBecameIdle;

  /// Null lets every deploy begin whatever other sessions are doing.
  final DeployHolds? _deployHolds;
  final Duration _holdRecheckInterval;
  Timer? _holdRecheck;
  Future<void> _lastAdvance = Future.value();
  Future<void> _lastQueueSave = Future.value();

  /// False until the jobs kept from before a restart are back in the queue, so
  /// that saving it cannot overwrite them.
  var _queueRestored = false;
  var _disposed = false;
  final WorkbenchProjectDirectory _projectDirectory;
  late final DeployConsole _console;
  late final DeployWaitQueue _waitQueue;
  late final ActiveDeploySlot _slot;
  DeploySessionPersistence? _persistence;
  DeployLedger? _ledger;
  final StreamController<DeployJob> _jobUpdatedController;

  DeployJob? get activeJob => _console.job;
  List<DeployJob> get waitingQueue => _waitQueue.jobs;

  /// Nothing is deploying or about to. Held deploys may wait for hours and
  /// survive a restart, so they do not count.
  bool get isIdle {
    if (_waitQueue.hasOneThatMayBegin) return false;
    return !(activeJob?.status.isActiveRunner ?? false);
  }

  String? get activeRunnerJobId {
    final job = activeJob;
    if (job == null || !job.status.isActiveRunner) return null;
    return job.jobId;
  }

  Stream<DeployJob> get jobUpdates => _jobUpdatedController.stream;
  Stream<List<DeployJob>> get queueUpdates => _waitQueue.updates;

  void attachLedger(DeployLedger? ledger) {
    _ledger = ledger;
    _console.attachLedger(ledger);
    _projectDirectory.attachLedger(ledger);
  }

  /// Takes up the deploy left running and the ones left waiting when Workbench
  /// restarted.
  Future<void> restorePersistedSession() async {
    final persistence = _persistence;
    if (persistence == null) return;
    final List<DeployJob> keptWaiting = await persistence.readWaitQueue();
    _queueRestored = true;
    _waitQueue.restore(keptWaiting);
    await _reclaimActive(persistence);
    await _advance();
  }

  Future<void> _reclaimActive(DeploySessionPersistence persistence) async {
    if (_slot.hasActiveRunner) return;

    final record = await persistence.read();
    if (record == null) return;

    final persistedJob = record.activeJob;
    if (persistedJob.status.isTerminal) {
      await persistence.clear(
        exitCodePath: record.exitCodePath,
        logPath: record.logPath,
      );
      return;
    }

    final pid = record.pid;
    if (pid == null) {
      await _slot.failInterrupted(
        job: persistedJob,
        projectPath: record.projectPath,
        message:
            'Deploy interrupted before the process started '
            '(workbench restarted).\n',
      );
      return;
    }

    final alive = await _slot.pidIsAlive(pid);
    if (!alive) {
      final exitCode = await _slot.readExitCode(record.exitCodePath) ?? -1;
      await _slot.finishAfterRestartExit(
        job: persistedJob,
        projectPath: record.projectPath,
        exitCode: exitCode,
        logPath: record.logPath,
      );
      return;
    }

    await _slot.adoptReclaimed(
      job: persistedJob,
      projectPath: record.projectPath,
      exitCodePath: record.exitCodePath,
      pid: pid,
      logPath: record.logPath,
    );
  }

  Future<List<DeployRunRecord>> listHistoryPage({
    DateTime? startedBefore,
  }) async {
    final ledger = _ledger;
    if (ledger == null) return const [];
    return ledger.listHistoryPage(startedBefore: startedBefore);
  }

  Future<List<WorkbenchProject>> listProjects() =>
      _projectDirectory.listProjects();

  Future<List<WorkbenchProject>> evaluateSourceChanges({
    void Function(SourceChangesProgress progress)? onProgress,
  }) {
    return _projectDirectory.evaluateSourceChanges(onProgress: onProgress);
  }

  Future<WorkbenchProject?> findProject(String projectId) =>
      _projectDirectory.find(projectId);

  Future<DeployJob> startDeploy({
    required String projectId,
    required Deploy deploy,
    String requestedBy = BuildRequester.workbenchApp,
    String? requestingSessionId,
    bool startsAnyway = false,
  }) async {
    final platform = deploy.platform;
    final project = await findProject(projectId);
    if (project == null) {
      throw UnknownProject(projectId);
    }
    if (!project.supports(platform)) {
      throw UnsupportedDeployPlatform(
        projectName: project.name,
        platformLabel: platform.label,
      );
    }

    final scriptExists = _deployScriptExists != null
        ? await _deployScriptExists()
        : await File(deployRbPath).exists();
    if (!scriptExists) {
      throw DeployScriptMissing(deployRbPath);
    }

    if (requestingSessionId != null) {
      await _deployHolds?.noteRequest(requestingSessionId, project);
    }

    final running = activeJob;
    if (running != null &&
        running.status.isActiveRunner &&
        running.projectId == projectId &&
        running.platform == platform) {
      return running;
    }
    final alreadyQueued = _waitQueue.findSameTarget(
      projectId: projectId,
      platform: platform,
    );
    if (alreadyQueued != null) {
      if (alreadyQueued.isHeld &&
          (requestingSessionId == null || startsAnyway)) {
        return startHeldAnyway(alreadyQueued.jobId);
      }
      // This session has now said it is done, which may end some holds.
      await _advance();
      throw DeployAlreadyQueued(await fetchJob(alreadyQueued.jobId));
    }

    final job = DeployJob(
      jobId: DeployJob.newId(),
      projectId: project.projectId,
      projectName: project.name,
      platform: platform,
      force: deploy.force,
      deploy: deploy,
      status: DeployJobStatus.waiting,
      log: '',
      createdAt: DateTime.now(),
      checklist: deploy.plannedChecklist(),
      requestedBy: requestedBy,
      requestingSessionId: requestingSessionId,
      startsAnyway: startsAnyway,
    );
    _waitQueue.enqueue(job);
    await _advance();
    return fetchJob(job.jobId);
  }

  /// Lets a held deploy begin without waiting for the sessions it is held for:
  /// at once, or in its turn when another is ongoing.
  Future<DeployJob> startHeldAnyway(String jobId) async {
    final DeployJob? held = _waitQueue.jobById(jobId);
    if (held == null) throw DeployJobNotFound(jobId);
    _waitQueue.update(held.copyWith(startsAnyway: true, hold: () => null));
    await _advance();
    return fetchJob(jobId);
  }

  /// Removes a waiting job. Returns false if [jobId] is not in the queue.
  bool cancelWaiting(String jobId) => _waitQueue.cancel(jobId);

  /// Stops the active deploy, optionally requiring it to match [expectedJobId].
  Future<bool> cancelOngoing({String? expectedJobId}) =>
      _slot.cancelOngoing(expectedJobId: expectedJobId);

  /// Moves a waiting job in the FIFO. Returns false if [jobId] is not queued
  /// or [toIndex] is out of range.
  bool moveWaitingJob({required String jobId, required int toIndex}) {
    return _waitQueue.moveToIndex(jobId: jobId, toIndex: toIndex);
  }

  Future<DeployJob> fetchJob(String jobId) async {
    final active = activeJob;
    if (active != null && active.jobId == jobId) return active;
    final waiting = _waitQueue.jobById(jobId);
    if (waiting != null) return waiting;
    final fromLedger = await _ledger?.fetchJob(jobId);
    if (fromLedger != null) return fromLedger;
    throw DeployJobNotFound(jobId);
  }

  Stream<String> watchLog(String jobId) => _console.watch(jobId);

  Future<void> dispose() async {
    _disposed = true;
    _holdRecheck?.cancel();
    await _lastQueueSave;
    await _slot.dispose();
    await _jobUpdatedController.close();
    await _waitQueue.dispose();
    await _console.dispose();
  }

  Future<void> _beginNextAfterActiveEnded() async {
    _slot.clearProcessHandles();
    await _advance();
    if (_slot.hasActiveRunner) return;
    unawaited(_slot.clearSession());
    onBecameIdle?.call();
  }

  /// Brings every hold up to date, then begins the first deploy that may, if
  /// none is ongoing. One at a time, so that two callers cannot both begin one.
  Future<void> _advance() => _lastAdvance = _lastAdvance.then((_) async {
    try {
      await _updateHoldsAndBeginNext();
    } catch (error, stackTrace) {
      // Thrown on, it would keep every later deploy from beginning.
      _log.warn('Could not begin the next deploy', error, stackTrace);
    }
  });

  Future<void> _updateHoldsAndBeginNext() async {
    if (_disposed) return;
    await Future.wait(_waitQueue.jobs.map(_updateHold));
    while (!_slot.hasActiveRunner && !_disposed) {
      final DeployJob? next = _waitQueue.takeNext();
      if (next == null) break;
      final project = await findProject(next.projectId);
      if (project == null || !project.supports(next.platform)) continue;
      final starting = next.copyWith(
        status: DeployJobStatus.queued,
        checklist: next.asDeploy.plannedChecklist(),
      );
      _console.begin(starting, projectPath: project.path);
      unawaited(_slot.start(starting, project));
    }
    _holdRecheck?.cancel();
    if (_disposed || !_waitQueue.jobs.any((job) => job.isHeld)) return;
    _holdRecheck = Timer(_holdRecheckInterval, () => unawaited(_advance()));
  }

  /// A deploy goes ahead when it cannot be told who is unfinished: holding it
  /// for that would hold it for good. Its log says so.
  Future<void> _updateHold(DeployJob waiting) async {
    final DeployHolds? deployHolds = _deployHolds;
    if (deployHolds == null || !waiting.waitsForOtherSessions) return;
    AgentWait? hold;
    var log = '';
    try {
      final project = await findProject(waiting.projectId);
      if (project == null) return;
      hold = await deployHolds.holdOn(waiting.requestingSessionId!, project);
    } catch (error, stackTrace) {
      _log.warn('Could not tell who is unfinished', error, stackTrace);
      log =
          'Did not wait for other sessions, because it could not be told '
          'whether any is still changing ${waiting.projectName}: $error\n\n';
    }
    // It may have been let go, or have left the queue, in the meantime.
    final DeployJob? current = _waitQueue.jobById(waiting.jobId);
    if (current == null || !current.waitsForOtherSessions) return;
    if (current.hold?.caption == hold?.caption && current.log == log) return;
    _waitQueue.update(current.copyWith(hold: () => hold, log: log));
  }

  void _saveWaitQueue() {
    final persistence = _persistence;
    if (persistence == null || !_queueRestored) return;
    final List<DeployJob> waiting = _waitQueue.jobs;
    _lastQueueSave = _lastQueueSave.then((_) async {
      try {
        await persistence.writeWaitQueue(waiting);
      } catch (error, stackTrace) {
        _log.warn('Could not save the waiting deploys', error, stackTrace);
      }
    });
  }

  void _emitJob(DeployJob job) {
    if (!_jobUpdatedController.isClosed) {
      _jobUpdatedController.add(job);
    }
  }
}
