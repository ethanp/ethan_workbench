import 'dart:async';

import 'package:flutter/foundation.dart';

import '../build/build_requester.dart';
import '../deploy/deploy.dart';
import '../deploy/deploy_job.dart';
import '../deploy/deploy_platform.dart';
import '../deploy/deploy_trigger.dart';
import '../mac_status/mac_status_kind.dart';
import '../run/local_run_registry.dart';
import '../run/synced_local_run_registry.dart';
import 'daemon_events_follower.dart';
import 'deploy_http_client.dart';
import 'last_known_status.dart';
import 'remote_source_repos.dart';
import 'route_to_daemon.dart';
import 'status_from_home_server.dart';
import 'synced_status.dart';
import 'synced_workbench_data.dart';

/// What the phone's screens read and ask. Status comes from the phone's synced
/// database alone, so that it is there with the Mac asleep. Commands, live logs,
/// diffs and the Mac's vitals go to the Mac, through the home server.
class PhoneSession({
  required final SyncedWorkbenchData syncedData,
  final DeployServerClient? _serverClient,
  final LastHeardFile _lastHeardFile = const LastHeardFile(),
}) {
  late final DeployServerClient _server =
      _serverClient ??
      DeployServerClient(
        requestedBy: BuildRequester.iphoneApp,
        route: RouteThroughHomeServer.fromEnv(),
      );

  late final _syncedStatus = SyncedStatus(syncedData);

  late final _lastKnownStatus = LastKnownStatusWatch(
    whyMacIsUnreachable: _server.whyMacIsUnreachable,
    lastAnsweredAt: _server.lastAnsweredAt,
    syncedData: syncedData,
    lastHeardFile: _lastHeardFile,
  );

  late final _statusUpdates = StatusFromHomeServer(
    server: _server,
    syncedData: syncedData,
    lastKnownStatus: _lastKnownStatus,
  );

  late final _localRunRegistry = SyncedLocalRunRegistry(
    syncedStatus: _syncedStatus,
    statusUpdates: _statusUpdates,
    server: _server,
  );

  late final _sourceRepos = RemoteSourceRepos(
    server: _server,
    readRepos: _syncedStatus.repos,
    recountRepos: _syncedStatus.repos,
  );

  LocalRunRegistry get localRunRegistry => _localRunRegistry;

  /// Null while what the screens show is current.
  ValueListenable<LastKnownStatus?> get lastKnownStatus => _lastKnownStatus;

  late final DeployTrigger deployTrigger = DeployTrigger(
    preferredPlatforms: const [DeployPlatform.ios, DeployPlatform.macos],
    statusUpdates: _statusUpdates,
    sourceRepos: _sourceRepos,
    listProjects: _syncedStatus.projects,
    // An open screen already has the Mac look for changes.
    evaluateSourceChanges: ({onProgress}) => _syncedStatus.projects(),
    fetchJob: _syncedStatus.deployJob,
    fetchActiveJob: () async =>
        (await _syncedStatus.deployQueue()).active?.firstOrNull,
    fetchDeployQueue: _syncedStatus.deployQueue,
    listDeployHistory: _syncedStatus.deployHistory,
    fetchBackupReport: _syncedStatus.backupReport,
    fetchFactoryReport: _syncedStatus.factory,
    fetchReleaseTrain: _syncedStatus.releaseTrain,
    fetchTestRuns: () async => (await _syncedStatus.factory()).testRuns,
    fetchHeldCheckouts: _syncedStatus.heldCheckouts,
    fetchOpenAgents: _syncedStatus.openAgents,
    fetchPlans: _syncedStatus.plans,
    fetchSlowChecks: _syncedStatus.slowChecks,
    watchLiveLog: _watchLiveLog,
    fetchFactoryVitals: _server.fetchFactoryReport,
    fetchFactoryTimeline: _server.fetchFactoryTimeline,
    fetchDashboard: _server.fetchDashboard,
    fetchFeedbackDeployEvidence: _server.fetchFeedbackDeployEvidence,
    startDeploy: ({required projectId, required deploy}) =>
        _startDeploy(projectId, deploy),
    cancelQueuedDeploy: (jobId) =>
        _changingDeployQueue(() => _server.cancelQueuedDeploy(jobId)),
    cancelOngoingDeploy: () =>
        _changingDeployQueue(_server.cancelOngoingDeploy),
    cancelDeployJob: (jobId) =>
        _changingDeployQueue(() => _server.cancelDeployJob(jobId)),
    reorderQueuedDeploy: ({required jobId, required toIndex}) =>
        _changingDeployQueue(
          () => _server.reorderQueuedDeploy(jobId: jobId, toIndex: toIndex),
        ),
    startHeldDeploy: (jobId) =>
        _changingDeployQueue(() => _server.startHeldDeploy(jobId)),
    pauseFactory: () => _changingFactory(_server.pauseFactory),
    resumeFactory: () => _changingFactory(_server.resumeFactory),
    stopFactory: ({ownerId}) =>
        _changingFactory(() => _server.stopFactory(ownerId: ownerId)),
    handOverCheckout: (checkout) => _statusUpdates.untilEffectArrives({
      MacStatusKind.heldCheckouts,
    }, () => _server.handOverCheckout(checkout)),
  );

  Future<T> _changingDeployQueue<T>(Future<T> Function() command) =>
      _statusUpdates.untilEffectArrives({MacStatusKind.deployQueue}, command);

  Future<DeployJob> _startDeploy(String projectId, Deploy deploy) async {
    final DeployJob started = await _changingDeployQueue(
      () => _server.startDeploy(projectId: projectId, deploy: deploy),
    );
    try {
      return await _syncedStatus.deployJob(started.jobId);
    } on NotSyncedYet {
      // Only until it has come down, which its screen waits for.
      return started;
    }
  }

  Future<void> _changingFactory(Future<void> Function() command) =>
      _statusUpdates.untilEffectArrives({MacStatusKind.factory}, command);

  Stream<String> _watchLiveLog(String jobId) {
    late final StreamController<String> logs;
    void addLogOf(DeployJob job) {
      if (job.jobId == jobId && !logs.isClosed) logs.add(job.log);
    }

    final jobEvents = DaemonEventsFollower<DeployJob>(
      name: 'Deploy log',
      open: () async* {
        // The events tell only what happens from here on.
        yield await _server.fetchJob(jobId);
        yield* _server.watchJobEvents();
      },
      onEvent: addLogOf,
    );
    logs = StreamController(
      onListen: jobEvents.start,
      onCancel: jobEvents.stop,
    );
    return logs.stream;
  }

  void startListening() {
    _localRunRegistry.startListening();
    _repoChanges ??= _statusUpdates
        .changes({MacStatusKind.repos}, pollEvery: Duration.zero)
        .listen((_) => unawaited(_sourceRepos.loadBeforeProjects()));
  }

  StreamSubscription<void>? _repoChanges;

  /// The app left the screen: nothing is asked until [resume].
  void pause() {
    _statusUpdates.pause();
    _lastKnownStatus.pause();
  }

  void resume() {
    _lastKnownStatus.resume();
    _statusUpdates.resume();
  }

  void close() {
    unawaited(_repoChanges?.cancel());
    _statusUpdates.close();
    unawaited(_localRunRegistry.close());
    _lastKnownStatus.dispose();
    _server.close();
    unawaited(syncedData.close());
  }
}
