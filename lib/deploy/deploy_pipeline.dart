import 'dart:async';
import 'dart:io';

import 'package:ethan_utils/headless.dart';

import '../factory/factory_timeline_record.dart';
import '../agents/agent_work.dart';
import '../agents/changes_since_install.dart';
import '../agents/deploy_holds.dart';
import '../build/build_lock_key.dart';
import '../build/build_locks.dart';
import '../build/build_requester.dart';
import '../projects/deploy_source_hasher.dart';
import '../projects/source_changes_progress.dart';
import '../projects/workbench_project.dart';
import '../release_train/owed_server_steps.dart';
import '../sync/deploy_ledger.dart';
import 'active_deploy_slot.dart';
import 'deploy.dart';
import 'deploy_console.dart';
import 'deploy_errors.dart';
import 'deploy_job.dart';
import 'deploy_platform.dart';
import 'deploy_queue_wait.dart';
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
    int? workers,
    Future<WorkbenchProject?> Function(String projectId)? resolveProject,
    this._deployScriptExists,
    ChangesSinceInstall? changesSinceInstall,
    this._deployHolds,
    this._reasonNotToStart,
    this._owedServerSteps,
    this._holdRecheckInterval = const Duration(seconds: 10),
    this.onBecameIdle,
  }) : _projectDirectory = WorkbenchProjectDirectory(
         flutterRoots: flutterRoots,
         resolveProject: resolveProject,
       ),
       _jobUpdatedController = StreamController<DeployJob>.broadcast() {
    _workerLimit =
        (workers ??
                int.tryParse(
                  Platform.environment['WORKBENCH_DEPLOY_WORKERS'] ?? '',
                ) ??
                1)
            .clamp(1, 2);
    _waitQueue = DeployWaitQueue(onQueueChanged: _saveWaitQueue);
    _buildLocks = buildLocks ?? BuildLocks();
    _lockChanges = _buildLocks.changes.listen((_) {
      if (!_disposed && !_restoring && _waitQueue.isNotEmpty) {
        unawaited(_advance());
      }
    });
    final runner = scriptRunner ?? DeployScriptRunner();
    _stagedInstalls = persistence != null && runner.stagesBuilds;
    for (var worker = 0; worker < 2; worker++) {
      final console = DeployConsole(
        onJobUpdated: _emitJob,
        mirrorsToDisk: worker == 0,
      );
      late final ActiveDeploySlot slot;
      slot = ActiveDeploySlot(
        deployRbPath: deployRbPath,
        scriptRunner: runner,
        console: console,
        onJobUpdated: _emitJob,
        onPromoteNext: () => _beginNextAfterActiveEnded(slot),
        buildLocks: _buildLocks,
        persistence: persistence?.forWorker(worker),
        lockWholeProject: _workerLimit > 1 || _stagedInstalls || worker > 0,
        isPidAlive: isPidAlive,
        changesSinceInstall: changesSinceInstall,
        deploysBefore: (job) async => await _ledger?.deploysBefore(job),
      );
      _workers.add((slot: slot, console: console));
    }
    _persistence = persistence;
    if (ledger != null) attachLedger(ledger);
  }

  final String deployRbPath;
  final Future<bool> Function()? _deployScriptExists;
  final void Function()? onBecameIdle;

  /// Null lets every deploy begin whatever other sessions are doing.
  final DeployHolds? _deployHolds;

  /// Why no deploy may start now, when something holds them all.
  final Future<String?> Function()? _reasonNotToStart;

  /// A deploy does not begin while a migration or server deploy it depends on
  /// is owed, not even one a person let go.
  final OwedServerSteps? _owedServerSteps;
  final Duration _holdRecheckInterval;
  Timer? _holdRecheck;
  Future<void> _lastAdvance = Future.value();
  Future<void> _lastQueueSave = Future.value();

  /// False until the jobs kept from before a restart are back in the queue, so
  /// that saving it cannot overwrite them.
  var _queueRestored = false;

  /// False until the deploys left running and waiting are taken up too.
  var _isSessionTakenUp = false;
  var _disposed = false;
  final WorkbenchProjectDirectory _projectDirectory;
  late final DeployWaitQueue _waitQueue;
  late final int _workerLimit;
  late final bool _stagedInstalls;
  final _workers = <({ActiveDeploySlot slot, DeployConsole console})>[];
  var _restoring = false;
  final Set<ActiveDeploySlot> _inUse = {};
  late final BuildLocks _buildLocks;
  late final StreamSubscription<void> _lockChanges;
  DeploySessionPersistence? _persistence;
  DeployLedger? _ledger;
  final StreamController<DeployJob> _jobUpdatedController;

  List<DeployJob> get activeJobs => [
    for (final worker in _workers)
      if (worker.slot.job case final job? when job.status.isActiveRunner) job,
  ];

  DeployJob? get activeJob => activeJobs.firstOrNull ?? _workers.first.slot.job;

  ActiveDeploySlot? _slotFor(String jobId) => _workers
      .map((worker) => worker.slot)
      .where((slot) => slot.job?.jobId == jobId)
      .firstOrNull;

  List<DeployJob> get waitingQueue => _waitQueue.jobs;

  /// Nothing is deploying or about to. Held deploys may wait for hours and
  /// survive a restart, so they do not count.
  bool get isIdle {
    if (_waitQueue.jobs.any((job) => !job.isHeld && !_owesServerStep(job))) {
      return false;
    }
    return _inUse.isEmpty;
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
    for (final worker in _workers) {
      worker.console.attachLedger(ledger);
    }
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
    _restoring = true;
    try {
      for (final (index, worker) in _workers.indexed) {
        await _reclaimActive(persistence.forWorker(index), worker.slot);
      }
    } finally {
      _restoring = false;
      _isSessionTakenUp = true;
    }
    await _advance();
  }

  Future<void> _reclaimActive(
    DeploySessionPersistence persistence,
    ActiveDeploySlot slot,
  ) async {
    if (slot.hasActiveRunner) return;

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

    _inUse.add(slot);
    final pid = record.pid;
    if (pid == null) {
      await slot.failInterrupted(
        job: persistedJob,
        projectPath: record.projectPath,
        message:
            'Deploy interrupted before the process started '
            '(workbench restarted).\n',
      );
      return;
    }

    final alive = await slot.pidIsAlive(pid);
    if (!alive) {
      final exitCode = await slot.readExitCode(record.exitCodePath) ?? -1;
      await slot.finishAfterRestartExit(
        job: persistedJob,
        projectPath: record.projectPath,
        exitCode: exitCode,
        logPath: record.logPath,
      );
      return;
    }

    await slot.adoptReclaimed(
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

  /// Every deploy that ended after [since], oldest first, and the ongoing ones
  /// that began after it.
  Future<List<InstallRun>> listInstalls({required DateTime since}) async {
    final Set<String> ongoingIds = {for (final job in activeJobs) job.jobId};
    return [
      for (final run in await _ledger?.runsEndedAfter(since) ?? const [])
        InstallRun.fromDeployRun(
          run,
          isOngoing: ongoingIds.contains(run.runId),
        ),
    ];
  }

  /// When the first deploy on record began; null without any.
  Future<DateTime?> readFirstInstall() async => _ledger?.firstRunStart();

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
    bool currentInputs = false,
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
    final String? holdReason = await _reasonNotToStart?.call();
    if (holdReason != null) throw NewWorkHeld(holdReason);

    if (requestingSessionId != null) {
      await _deployHolds?.noteRequest(requestingSessionId, project);
    }

    if (currentInputs &&
        deploy.desiredSourceHash == null &&
        !deploy.installStep.existingBuild &&
        activeJobs.any(
          (job) => job.projectId == projectId && job.platform == platform,
        )) {
      deploy = Deploy.full(
        platform: platform,
        force: deploy.force,
        batchId: deploy.batchId,
        desiredSourceHash: await DeploySourceHasher.sourceHash(
          projectPath: project.path,
          platform: platform,
        ),
      );
    }

    final running = activeJobs
        .where((job) => job.projectId == projectId && job.platform == platform)
        .firstOrNull;
    if (running != null &&
        running.status.isActiveRunner &&
        running.projectId == projectId &&
        running.platform == platform &&
        running.force == deploy.force &&
        running.asDeploy.installStep.existingBuild ==
            deploy.installStep.existingBuild &&
        (deploy.desiredSourceHash == null ||
            deploy.desiredSourceHash == running.capturedSourceHash)) {
      return running;
    }
    final alreadyQueued = _waitQueue.findSameTarget(
      projectId: projectId,
      platform: platform,
    );
    if (alreadyQueued != null) {
      if (alreadyQueued.isHeld &&
          (requestingSessionId == null || startsAnyway)) {
        return startHeldAnyway(
          alreadyQueued.jobId,
          isBackground: deploy.isBackground,
        );
      }
      final queuedDeploy = alreadyQueued.asDeploy;
      final desired = deploy.desiredSourceHash;
      if (desired != null &&
          !deploy.installStep.existingBuild &&
          !queuedDeploy.installStep.existingBuild &&
          deploy.force == queuedDeploy.force) {
        final updated = alreadyQueued.copyWith(
          deploy: Deploy.full(
            platform: platform,
            force: deploy.force,
            batchId: queuedDeploy.batchId,
            desiredSourceHash: desired,
          ),
        );
        _waitQueue.update(updated);
        if (!deploy.isBackground) _waitQueue.promote(updated.jobId);
        await _advance();
        return fetchJob(updated.jobId);
      }
      if (!deploy.isBackground &&
          alreadyQueued.isBackground &&
          deploy.force == queuedDeploy.force &&
          deploy.installStep.existingBuild ==
              queuedDeploy.installStep.existingBuild) {
        _waitQueue.promote(alreadyQueued.jobId);
        await _advance();
        return fetchJob(alreadyQueued.jobId);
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
      isBackground: deploy.isBackground,
    );
    _waitQueue.enqueue(job);
    await _advance();
    return fetchJob(job.jobId);
  }

  /// Lets a held deploy begin without waiting for the sessions it is held for:
  /// at once, or in its turn when another is ongoing. Unless asked as part of a
  /// background request, someone now waits on it.
  Future<DeployJob> startHeldAnyway(
    String jobId, {
    bool isBackground = false,
  }) async {
    if (!isBackground) _waitQueue.promote(jobId);
    final DeployJob? held = _waitQueue.jobById(jobId);
    if (held == null) throw DeployJobNotFound(jobId);
    _waitQueue.update(held.copyWith(startsAnyway: true, hold: () => null));
    await _advance();
    return fetchJob(jobId);
  }

  /// Removes a waiting job. Returns false if [jobId] is not in the queue.
  bool cancelWaiting(String jobId) => _waitQueue.cancel(jobId);

  /// Stops the active deploy, optionally requiring it to match [expectedJobId].
  Future<bool> cancelOngoing({String? expectedJobId}) async {
    final jobId = expectedJobId ?? activeRunnerJobId;
    if (jobId == null) return false;
    return await _slotFor(jobId)?.cancelOngoing(expectedJobId: jobId) ?? false;
  }

  /// Moves a waiting job in the FIFO. Returns false if [jobId] is not queued
  /// or [toIndex] is out of range.
  bool moveWaitingJob({required String jobId, required int toIndex}) {
    return _waitQueue.moveToIndex(jobId: jobId, toIndex: toIndex);
  }

  Future<DeployJob> fetchJob(String jobId) async {
    final active = _slotFor(jobId)?.job;
    if (active != null) return active;
    final waiting = _waitQueue.jobById(jobId);
    if (waiting != null) return waiting;
    final fromLedger = await _ledger?.fetchJob(jobId);
    if (fromLedger != null) return fromLedger;
    if (_persistence != null && !_isSessionTakenUp) {
      throw const DeployJobsNotTakenUp();
    }
    throw DeployJobNotFound(jobId);
  }

  Stream<String> watchLog(String jobId) =>
      _workers
          .where((worker) => worker.slot.job?.jobId == jobId)
          .firstOrNull
          ?.console
          .watch(jobId) ??
      const Stream.empty();

  Future<void> dispose() async {
    _disposed = true;
    _holdRecheck?.cancel();
    await _lockChanges.cancel();
    await _lastAdvance;
    await _lastQueueSave;
    for (final worker in _workers) {
      await worker.slot.dispose();
      await worker.console.dispose();
    }
    await _jobUpdatedController.close();
    await _waitQueue.dispose();
  }

  Future<void> _beginNextAfterActiveEnded(ActiveDeploySlot slot) async {
    slot.clearProcessHandles();
    _inUse.remove(slot);
    if (_restoring || _disposed) return;
    await _advance();
    if (isIdle) onBecameIdle?.call();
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
    if (_disposed) return;
    final now = DateTime.now();
    for (final job in _waitQueue.jobs) {
      final holder = _buildKeys(job)
          .map(_buildLocks.holderOf)
          .nonNulls
          .firstOrNull;
      final String? owedStep = _owedServerSteps?.holding(job.projectId);
      final String? waitingFor = owedStep == null
          ? holder?.description
          : OwedServerSteps.described(owedStep);
      final DeployWaitCause cause = job.isHeld
          ? DeployWaitCause.hold
          : owedStep != null
          ? DeployWaitCause.serverStep
          : holder != null
          ? DeployWaitCause.buildLock
          : DeployWaitCause.worker;
      if (job.waitingFor != waitingFor || job.queueWait.cause != cause) {
        _waitQueue.update(
          job.copyWith(
            waitingFor: () => waitingFor,
            queueWait: job.queueWait.cause == cause
                ? null
                : job.queueWait.turnedTo(
                    cause,
                    now: now,
                    enqueuedAt: job.createdAt,
                  ),
          ),
        );
      }
    }
    // Read before choosing as well as after: the finisher is another process,
    // and may strike a step off between the two.
    final bool wasOwing = _waitQueue.jobs.any(_owesServerStep);
    while (!_disposed && _hasWorkerCapacity) {
      final DeployJob? candidate = _waitQueue.nextToBegin(_canDispatch);
      if (candidate == null) break;
      final worker = _workers.firstWhere(
        (worker) => !_inUse.contains(worker.slot),
      );
      final project = await findProject(candidate.projectId);
      if (_disposed) break;
      final next = _waitQueue.jobById(candidate.jobId);
      if (next == null || !_canDispatch(next)) continue;
      if (project == null || !project.supports(next.platform)) {
        _waitQueue.cancel(next.jobId);
        continue;
      }
      _waitQueue.begin(next.jobId);
      final dispatchedAt = DateTime.now();
      final starting = next.copyWith(
        dispatchedAt: dispatchedAt,
        queueWait: next.queueWait.turnedTo(
          null,
          now: dispatchedAt,
          enqueuedAt: next.createdAt,
        ),
        waitingFor: () => null,
        status: DeployJobStatus.queued,
        checklist: next.asDeploy.plannedChecklist(),
      );
      _inUse.add(worker.slot);
      worker.console.begin(starting, projectPath: project.path);
      unawaited(worker.slot.start(starting, project));
    }
    _holdRecheck?.cancel();
    // Nothing tells the pipeline that a hold has ended, so it looks again.
    if (_disposed ||
        !wasOwing &&
            !_waitQueue.jobs.any((job) => job.isHeld || _owesServerStep(job))) {
      return;
    }
    _holdRecheck = Timer(_holdRecheckInterval, () => unawaited(_advance()));
  }

  bool get _hasWorkerCapacity =>
      _inUse.length < (_stagedInstalls ? _workers.length : _workerLimit) &&
      _inUse.where((slot) => slot.usesBuildWorker).length < _workerLimit;

  bool _owesServerStep(DeployJob job) =>
      _owedServerSteps?.holding(job.projectId) != null;

  Iterable<BuildLockKey> _buildKeys(DeployJob job) sync* {
    final platforms = _workerLimit > 1 || _stagedInstalls
        ? DeployPlatform.values
        : [job.platform];
    for (final platform in platforms) {
      yield BuildLockKey(projectId: job.projectId, platform: platform);
    }
  }

  bool _canDispatch(DeployJob job) =>
      !job.isHeld &&
      !_owesServerStep(job) &&
      _buildKeys(job).every(_buildLocks.isAvailable) &&
      (_workerLimit == 1 && !_stagedInstalls ||
          !activeJobs.any(
            (running) =>
                running.projectId == job.projectId ||
                (running.platform == DeployPlatform.ios &&
                    job.platform == DeployPlatform.ios &&
                    (!_stagedInstalls ||
                        running.asDeploy.installStep.existingBuild ||
                        job.asDeploy.installStep.existingBuild)),
          ));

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
