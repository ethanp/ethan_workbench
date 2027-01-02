import '../checks/test_run_log.dart';

import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:ethan_sync/headless.dart';
import 'package:ethan_utils/headless.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;
import 'package:powersync_core/sqlite_async.dart';
import 'package:shelf/shelf.dart';

import 'agent_http_routes.dart';
import 'feedback_deploy_lookup.dart';
import '../feedback_service/feedback_service_client.dart';
import 'daemon_code.dart';
import 'daemon_restart_after_queue.dart';
import '../agents/agents_at_work.dart';
import '../agents/changes_since_install.dart';
import '../feedback/received_feedback.dart';
import '../agents/deploy_holds.dart';
import '../agents/feedback_session_plans.dart';
import '../backups/backup_report.dart';
import '../backups/backup_report_reader.dart';
import '../backups/mac_backups_folder.dart';
import '../build/build_locks.dart';
import '../dashboard/dashboard_history.dart';
import '../dashboard/dashboard_recorder.dart';
import '../dashboard/dashboard_report.dart';
import '../dashboard/installed_app_readings.dart';
import '../factory/factory_hold.dart';
import '../factory/machine_vitals_history.dart';
import '../mac_link/mac_link.dart';
import '../release_train/feedback_copies.dart';
import '../release_train/json_lines.dart';
import '../release_train/recorded_train.dart';
import '../release_train/train_queue.dart';
import '../commit/repo_commit_submissions.dart';
import '../deploy/deploy_errors.dart';
import '../deploy/deploy_job.dart';
import '../deploy/deploy_pipeline.dart';
import '../deploy/deploy_queue.dart';
import '../session_bays/bay_hold.dart';
import '../session_starter/served_feedback.dart';
import '../deploy/deploy_run_record.dart';
import '../deploy/deploy_session_persistence.dart';
import '../deploy/deploy.dart';
import '../deploy/deploy_trigger.dart';
import '../factory/factory_command.dart';
import '../mac_status/mac_status_kind.dart';
import '../mac_status/mac_status_publisher.dart';
import '../power/mac_power_reading.dart';
import '../projects/checkout_source_repos.dart';
import '../projects/source_changes_progress.dart';
import '../projects/workbench_project.dart';
import '../release_train/owed_server_steps.dart';
import '../run/local_run_registry.dart';
import '../claude_limits/claude_limits_reader.dart';
import '../sync/deploy_ledger.dart';
import 'deploy_http_server.dart';
import 'known_repos.dart';
import 'repo_http_routes.dart';
import 'request_origin.dart';
import 'server_config.dart';
import 'server_endpoint.dart';
import '../version_skew/workbench_version.dart';

const _log = ELogger('DeployServer');

/// Mac façade: deploy workbench, its HTTP API on loopback and the Mac link.
class DeployServer({
  ServerConfig? config,
  final void Function()? onExitRequested,
  Future<String?> Function()? daemonCompileProblem,

  /// Required, so that a test cannot read this Mac's open sessions unnoticed.
  required final AgentsAtWork _agentsAtWork,

  /// The daemon's chip sampler, for the Factory report.
  final MacPowerReading Function()? readPower,

  /// Whether it takes the Mac link once it serves the daemon's port. Only what
  /// really stands for this Mac does: the home server keeps one link, and a
  /// newer one takes its place.
  final bool keepsMacLink = false,
}) {
  this {
    _deployPipeline = DeployPipeline(
      flutterRoots: _config.flutterRoots,
      deployRbPath: _config.deployRbPath,
      persistence: DeploySessionPersistence(),
      buildLocks: _buildLocks,
      onBecameIdle: () => _restartAfterQueue?.becameIdle(),
      changesSinceInstall: ChangesSinceInstall(
        agentsAtWork: _agentsAtWork,
        fetchFeedback: _fetchAllFeedback,
      ),
      deployHolds: DeployHolds(agentsAtWork: _agentsAtWork),
      reasonNotToStart: _factoryCommand.reasonNotToStart,
      owedServerSteps: OwedServerSteps(_codeRoot),
    );
    final restartAfterQueue = DaemonRestartAfterQueue(
      isIdle: () =>
          _deployPipeline.isIdle &&
          _localRunRegistry.startingRuns.isEmpty &&
          _commitSubmissions.isIdle,
      compileProblem:
          daemonCompileProblem ??
          DaemonCode(path.dirname(_config.deployRbPath)).compileProblem,
      restartDaemon: _exitAfterHttpResponse,
    );
    _restartAfterQueue = restartAfterQueue;
    _localRunRegistry = MacLocalRunRegistry(buildLocks: _buildLocks);
    _localRunRegistry.changes.listen((_) => restartAfterQueue.becameIdle());
    final knownRepos = KnownRepos(
      sourceRepos: _sourceRepos,
      listProjects: listProjects,
      workspaceFolder: path.dirname(_config.flutterRoots.first),
    );
    _agentRoutes = AgentHttpRoutes(
      agentsAtWork: _agentsAtWork,
      feedbackPlans: FeedbackSessionPlans(
        fetchOpenFeedback: _fetchOpenFeedback,
      ),
      knownRepos: knownRepos,
      waitingDeploys: () => _deployPipeline.waitingQueue,
    );
    _httpServer = DeployHttpServer(
      config: _config,
      deployPipeline: _deployPipeline,
      localRunRegistry: _localRunRegistry,
      buildLocks: _buildLocks,
      backupReportReader: _backupReportReader,
      restartAfterQueue: restartAfterQueue,
      repoRoutes: RepoHttpRoutes(
        submissions: _commitSubmissions,
        knownRepos: knownRepos,
        readOpenAgents: _agentRoutes.readOpenAgents,
      ),
      agentRoutes: _agentRoutes,
      factoryCommand: _factoryCommand,
      dashboardRecorder: _dashboardRecorder,
      claudeLimits: _claudeLimits,
      requestOrigin: RequestOrigin(openSessions: _agentsAtWork.openSessions),
      macStatusPublisher: () => _macStatusPublisher,
    );
  }

  final ServerConfig _config = config ?? ServerConfig();
  final MacPowerReading Function()? _readPower = readPower;
  final BuildLocks _buildLocks = BuildLocks();
  late final _factoryCommand = FactoryCommand(
    path.dirname(_config.deployRbPath),
    fetchBayStints: _fetchBayStints,
    fetchOpenItemApps: _fetchOpenItemApps,
    listInstalls: (since) => _deployPipeline.listInstalls(since: since),
    readFirstInstall: () => _deployPipeline.readFirstInstall(),
    readPower: readPower,
  );
  late final DashboardRecorder _dashboardRecorder = DashboardRecorder(
    history: DashboardHistory(
      File(path.join(FactoryHold.onThisMac().folder, 'dashboard-history.json')),
    ),
    limitsFile: File(
      path.join(path.dirname(_config.deployRbPath), 'dashboard_limits.json'),
    ),
    appReadings: InstalledAppReadings(),
    fetchFeedback: _fetchAllFeedback,
    listDeploys: listDeployHistory,
    fetchOpenAgents: () => _agentRoutes.readOpenAgents(),
    fetchBackups: fetchBackupReport,
    listProjects: listProjects,
    testRunLog: TestRunLog.onThisMac(),
    readTrains: _readTrains,
    readVitals: MachineVitalsHistory(
      File(path.join(FactoryHold.onThisMac().folder, 'vitals-history.json')),
    ).read,
    readPower: () => _readPower?.call() ?? const MacPowerReading(),
    readLinkOutage: () => _macLink?.outage,
    hold: FactoryHold.onThisMac(),
    readDisk: FactoryHold.dataVolume,
    readClaudeLimits: () => _claudeLimits.latest,
    readBayHolds: _readBayHolds,
    coreCount: Platform.numberOfProcessors,
  );

  late final ClaudeLimitsReader _claudeLimits = ClaudeLimitsReader.onThisMac(
    folder: FactoryHold.onThisMac().folder,
  );

  Future<List<BayHold>> _readBayHolds() async => BayHold.whileShipping(
    isTrainRunning:
        TrainQueue(FeedbackCopies(_codeRoot).root).running() != null,
    deployingProjectName: (await fetchDeployQueue()).deployingProjectName,
  );

  /// `Active/`, two above Workbench.
  String get _codeRoot =>
      path.dirname(path.dirname(path.dirname(_config.deployRbPath)));

  List<RecordedTrain> _readTrains() => RecordedTrain.finishedIn(
    JsonLines(
      path.join(
        TrainQueue(FeedbackCopies(_codeRoot).root).folder,
        'timings.jsonl',
      ),
    ).read(),
  );

  Future<List<ReceivedFeedback>> _fetchAllFeedback() async => [
    for (final feedback
        in (await _feedbackService.get('/feedback?status=all'))['feedback']
            as List<dynamic>)
      ReceivedFeedback.fromJson(feedback as Map<String, dynamic>),
  ];

  late final _feedbackService = FeedbackServiceClient(
    urls: [
      for (final host in HomeServerEnv.hostCandidates())
        'http://$host:$homeServerServicePort',
    ],
    password: HomeServerEnv.feedbackPassword(),
    httpClient: http.Client(),
  );
  late final _backupReportReader = BackupReportReader(
    flutterRoots: _config.flutterRoots,
    macBackupsFolder: MacBackupsFolder.ofThisMac,
  );
  late final _sourceRepos = CheckoutSourceRepos(
    agentsAtWork: _agentsAtWork,
    flutterRoots: _config.flutterRoots,
  );
  late final _commitSubmissions = RepoCommitSubmissions(
    onBecameIdle: () => _restartAfterQueue?.becameIdle(),
  );
  DaemonRestartAfterQueue? _restartAfterQueue;
  late final DeployPipeline _deployPipeline;
  late final AgentHttpRoutes _agentRoutes;
  late final DeployHttpServer _httpServer;
  late final MacLocalRunRegistry _localRunRegistry;
  MacStatusPublisher? _macStatusPublisher;
  final List<StreamSubscription<void>> _macStatusChanges = [];

  ServerConfig get config => _config;
  DeployJob? get activeJob => _deployPipeline.activeJob;
  List<DeployJob> get waitingQueue => _deployPipeline.waitingQueue;
  Stream<DeployJob> get jobUpdates => _deployPipeline.jobUpdates;
  Stream<List<DeployJob>> get queueUpdates => _deployPipeline.queueUpdates;
  LocalRunRegistry get localRunRegistry => _localRunRegistry;
  BuildLocks get buildLocks => _buildLocks;
  bool get isRunning => _httpServer.isRunning;
  int? get boundPort => _httpServer.boundPort;

  /// In-process deploy UI trigger (iOS + macOS).
  DeployTrigger get localDeployTrigger => DeployTrigger(
    sourceRepos: _sourceRepos,
    listProjects: listProjects,
    evaluateSourceChanges: evaluateSourceChanges,
    startDeploy: startDeploy,
    fetchJob: fetchJob,
    fetchActiveJob: () async {
      final job = activeJob;
      if (job == null || job.status.isTerminal) return null;
      return job;
    },
    listDeployHistory: listDeployHistory,
    fetchBackupReport: fetchBackupReport,
    fetchFactoryReport: _factoryCommand.report,
    fetchFactoryVitals: _factoryCommand.report,
    fetchReleaseTrain: _factoryCommand.releaseTrain,
    fetchTestRuns: _factoryCommand.testRuns,
    fetchFactoryTimeline: _factoryCommand.timeline,
    fetchDashboard: fetchDashboard,
    fetchHeldCheckouts: _factoryCommand.heldCheckouts,
    handOverCheckout: _factoryCommand.handOver,
    pauseFactory: _factoryCommand.pause,
    resumeFactory: _factoryCommand.resume,
    stopFactory: _factoryCommand.stop,
    fetchOpenAgents: _agentRoutes.readOpenAgents,
    fetchPlans: _agentRoutes.readPlans,
    fetchSlowChecks: TestRunLog.onThisMac().readSlowChecks,
    fetchFeedbackDeployEvidence: FeedbackDeployLookup(
      listProjects: listProjects,
      activeJobs: () => _deployPipeline.activeJobs,
      fetchJob: _deployPipeline.fetchJob,
    ).lookup,
    fetchDeployQueue: fetchDeployQueue,
    cancelQueuedDeploy: cancelQueuedDeploy,
    cancelOngoingDeploy: cancelOngoingDeploy,
    cancelDeployJob: (jobId) async {
      await _deployPipeline.cancelOngoing(expectedJobId: jobId);
    },
    reorderQueuedDeploy: reorderQueuedDeploy,
    startHeldDeploy: startHeldDeploy,
    jobUpdates: jobUpdates,
    queueUpdates: queueUpdates,
  );

  Future<List<ServedFeedback>> _fetchOpenFeedback() async => [
    for (final feedback
        in (await _feedbackService.get('/feedback?status=open'))['feedback']
            as List<dynamic>)
      ServedFeedback(feedback as Map<String, dynamic>),
  ];

  Future<Map<String, String>> _fetchOpenItemApps() async => {
    for (final feedback in await _fetchOpenFeedback())
      feedback.id: feedback.json['app'] as String,
  };

  Future<Map<String, dynamic>> _fetchBayStints(DateTime since) =>
      _feedbackService.get(
        '/bay-stints?since=${since.toUtc().toIso8601String()}',
      );

  Handler buildHandler() => _httpServer.buildHandler();

  Future<List<WorkbenchProject>> listProjects() =>
      _deployPipeline.listProjects();

  Future<List<WorkbenchProject>> evaluateSourceChanges({
    void Function(SourceChangesProgress progress)? onProgress,
  }) {
    return _deployPipeline.evaluateSourceChanges(onProgress: onProgress);
  }

  Future<DeployJob> startDeploy({
    required String projectId,
    required Deploy deploy,
  }) {
    return _deployPipeline.startDeploy(projectId: projectId, deploy: deploy);
  }

  Future<DeployJob> fetchJob(String jobId) => _deployPipeline.fetchJob(jobId);

  Future<List<DeployRunRecord>> listDeployHistory({DateTime? startedBefore}) =>
      _deployPipeline.listHistoryPage(startedBefore: startedBefore);

  Future<DashboardReport> fetchDashboard() =>
      _dashboardRecorder.report(clock.now());

  Future<BackupReport> fetchBackupReport() => _backupReportReader.read();

  Future<DeployQueue> fetchDeployQueue() async => DeployQueue(
    waiting: waitingQueue,
    active: _deployPipeline.activeJobs,
    restartAfterQueue: restartAfterQueueScheduled,
  );

  Future<void> cancelQueuedDeploy(String jobId) async {
    if (!_deployPipeline.cancelWaiting(jobId)) {
      throw DeployJobNotFound(jobId);
    }
  }

  Future<void> cancelOngoingDeploy() async {
    await _deployPipeline.cancelOngoing();
  }

  Future<void> reorderQueuedDeploy({
    required String jobId,
    required int toIndex,
  }) async {
    if (!_deployPipeline.moveWaitingJob(jobId: jobId, toIndex: toIndex)) {
      throw DeployJobNotFound(jobId);
    }
  }

  Future<void> startHeldDeploy(String jobId) =>
      _deployPipeline.startHeldAnyway(jobId);

  void attachLedger(DeployLedger ledger) {
    _deployPipeline.attachLedger(ledger);
  }

  /// Publishes this Mac's status through [syncedDatabase] once
  /// [restoreDeploySession] has run, so that a restart never shows an empty
  /// queue.
  void publishStatusThrough(SqliteConnection syncedDatabase) {
    final publisher = MacStatusPublisher(
      database: syncedDatabase,
      readReport: _httpServer.reportOf,
    );
    _macStatusPublisher = publisher;
    _macStatusChanges.addAll([
      queueUpdates.listen(
        (_) => publisher.noteChange(MacStatusKind.deployQueue),
      ),
      jobUpdates.listen((job) {
        publisher.noteChange(MacStatusKind.deployQueue);
        // The list says when each was last deployed, and what failed.
        if (job.status.isTerminal) {
          publisher.noteChange(MacStatusKind.projects);
        }
      }),
      _localRunRegistry.changes.listen(
        (_) => publisher.noteChange(MacStatusKind.localRuns),
      ),
    ]);
  }

  bool get restartAfterQueueScheduled => _restartAfterQueue?.scheduled ?? false;

  /// Arm a restart once the deploy queue and active run are idle.
  Future<DaemonRestartAttempt> enqueueRestartAfterQueue() =>
      _restartAfterQueue!.enqueue();

  void _exitAfterHttpResponse() {
    if (onExitRequested != null) _macLink?.announceRestart();
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 250), () {
        onExitRequested?.call();
      }),
    );
  }

  MacLink? _macLink;
  Timer? _vitalsSampling;
  Timer? _dashboardRecording;

  /// Also records the Mac's vitals each minute while serving.
  Future<void> start({bool takeOverOccupiedPort = false}) async {
    await _httpServer.start(takeOverOccupiedPort: takeOverOccupiedPort);
    if (keepsMacLink && _macLink == null) _startMacLink();
    _vitalsSampling ??= Timer.periodic(
      const Duration(minutes: 1),
      (_) => unawaited(_recordVitals()),
    );
    _dashboardRecording ??= Timer.periodic(
      const Duration(minutes: 5),
      (_) => unawaited(_recordDashboard()),
    );
  }

  /// Records the day's figures and leaves the home server a copy, which the
  /// phone reads while the Mac sleeps.
  Future<void> _recordDashboard() async {
    try {
      await _dashboardRecorder.record(clock.now());
      final Map<String, dynamic> answer = await _feedbackService.put(
        '/dashboard-snapshot',
        WorkbenchVersion.stamped((await fetchDashboard()).toJson()),
      );
      _dashboardRecorder.phonePushProblem =
          answer['phoneAlertsProblem'] as String?;
      // Errors too: one escaping this timer would end the daemon, and any
      // deploy it was running.
    } catch (error, stackTrace) {
      _log.warn('Could not record the Dashboard', error, stackTrace);
    }
  }

  void _startMacLink() {
    if (!HomeServerEnv.isFeedbackConfigured() || serverPassword.isEmpty) {
      _log.warn('No Mac link: the home server or a password is not configured');
      return;
    }
    _macLink = MacLink(
      serviceUrls: _feedbackService.urls,
      feedbackPassword: HomeServerEnv.feedbackPassword(),
      daemonPassword: serverPassword,
      handler: buildHandler(),
    )..start();
  }

  Future<void> stop() async {
    _vitalsSampling?.cancel();
    _vitalsSampling = null;
    _dashboardRecording?.cancel();
    _dashboardRecording = null;
    final MacLink? macLink = _macLink;
    _macLink = null;
    await macLink?.stop();
    await _httpServer.stop();
  }

  Future<void> _recordVitals() async {
    try {
      await _factoryCommand.recordVitals();
    } on Exception catch (error, stackTrace) {
      _log.warn("Could not record the Mac's vitals", error, stackTrace);
    }
  }

  /// Reclaim a `flutter run` left alive across workbench hot restart.
  Future<void> restoreLocalRun() => _localRunRegistry.restorePersisted();

  /// Reclaim a deploy left running across workbench hot restart.
  Future<void> restoreDeploySession() async {
    await _deployPipeline.restorePersistedSession();
    _macStatusPublisher?.start();
  }

  Future<void> dispose() async {
    _macStatusPublisher?.stop();
    for (final changes in _macStatusChanges) {
      await changes.cancel();
    }
    await _localRunRegistry.dispose();
    await stop();
    await _deployPipeline.dispose();
  }
}
