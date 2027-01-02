import 'dart:async';

import '../backups/backup_report.dart';
import '../deploy/deploy_job.dart';
import '../deploy/deploy_queue.dart';
import '../deploy/deploy_run_record.dart';
import '../deploy/deploy.dart';
import '../deploy/deploy_trigger.dart';
import '../phone/daemon_events_follower.dart';
import '../phone/deploy_http_client.dart';
import '../phone/remote_source_repos.dart';
import '../projects/source_changes_progress.dart';
import '../projects/source_repos.dart';
import '../projects/workbench_project.dart';
import '../run/local_run_registry.dart';
import '../run/remote_local_run_registry.dart';

/// What the Mac app's screens ask of the running daemon, and the events it
/// follows.
class DaemonSession({required final DeployServerClient deployServerClient}) {
  this {
    _localRunRegistry = RemoteLocalRunRegistry(server: deployServerClient);
  }

  final _jobUpdatesController = StreamController<DeployJob>.broadcast();
  late final RemoteLocalRunRegistry _localRunRegistry;

  late final _remoteSourceRepos = RemoteSourceRepos(
    server: deployServerClient,
    readRepos: deployServerClient.fetchRepos,
    recountRepos: deployServerClient.recountRepos,
  );

  late final _jobEvents = DaemonEventsFollower<DeployJob>(
    name: 'Deploy events',
    open: deployServerClient.watchJobEvents,
    onEvent: _jobUpdatesController.add,
  );

  Stream<DeployJob> get jobUpdates => _jobUpdatesController.stream;

  LocalRunRegistry get localRunRegistry => _localRunRegistry;

  DeployTrigger deployTrigger({
    /// The Mac app's own checkouts; null reads them through the daemon.
    SourceRepos? sourceRepos,
  }) {
    return DeployTrigger(
      sourceRepos: sourceRepos ?? _remoteSourceRepos,
      listProjects: listProjects,
      evaluateSourceChanges: evaluateSourceChanges,
      startDeploy: startDeploy,
      fetchJob: fetchJob,
      fetchActiveJob: fetchActiveJob,
      listDeployHistory: listDeployHistory,
      fetchBackupReport: fetchBackupReport,
      fetchFactoryReport: deployServerClient.fetchFactoryReport,
      fetchFactoryVitals: deployServerClient.fetchFactoryReport,
      fetchReleaseTrain: deployServerClient.fetchReleaseTrain,
      fetchTestRuns: deployServerClient.fetchTestRuns,
      fetchFactoryTimeline: deployServerClient.fetchFactoryTimeline,
      fetchDashboard: deployServerClient.fetchDashboard,
      fetchHeldCheckouts: deployServerClient.fetchHeldCheckouts,
      handOverCheckout: deployServerClient.handOverCheckout,
      pauseFactory: deployServerClient.pauseFactory,
      resumeFactory: deployServerClient.resumeFactory,
      stopFactory: deployServerClient.stopFactory,
      fetchOpenAgents: deployServerClient.fetchOpenAgents,
      fetchPlans: deployServerClient.fetchPlans,
      fetchSlowChecks: deployServerClient.fetchSlowChecks,
      fetchFeedbackDeployEvidence:
          deployServerClient.fetchFeedbackDeployEvidence,
      fetchDeployQueue: fetchDeployQueue,
      cancelQueuedDeploy: cancelQueuedDeploy,
      cancelOngoingDeploy: cancelOngoingDeploy,
      cancelDeployJob: deployServerClient.cancelDeployJob,
      reorderQueuedDeploy: reorderQueuedDeploy,
      startHeldDeploy: deployServerClient.startHeldDeploy,
      jobUpdates: jobUpdates,
    );
  }

  void startListening() {
    _jobEvents.start();
    _localRunRegistry.startListening();
  }

  void stopListening() {
    _jobEvents.stop();
    _localRunRegistry.stopListening();
  }

  /// Does nothing unless listening.
  void reopenEventStreams() {
    _jobEvents.reopen();
    _localRunRegistry.reopenEventStream();
  }

  Future<List<WorkbenchProject>> listProjects() =>
      deployServerClient.listProjects();

  Future<List<WorkbenchProject>> evaluateSourceChanges({
    void Function(SourceChangesProgress progress)? onProgress,
  }) {
    return deployServerClient.evaluateSourceChanges();
  }

  Future<DeployJob> startDeploy({
    required String projectId,
    required Deploy deploy,
  }) {
    return deployServerClient.startDeploy(projectId: projectId, deploy: deploy);
  }

  Future<DeployJob> fetchJob(String jobId) =>
      deployServerClient.fetchJob(jobId);

  Future<DeployJob?> fetchActiveJob() => deployServerClient.fetchActiveJob();

  Future<List<DeployRunRecord>> listDeployHistory({DateTime? startedBefore}) =>
      deployServerClient.listDeployHistory(startedBefore: startedBefore);

  Future<BackupReport> fetchBackupReport() =>
      deployServerClient.fetchBackupReport();

  Future<DeployQueue> fetchDeployQueue() =>
      deployServerClient.fetchDeployQueue();

  Future<void> cancelQueuedDeploy(String jobId) =>
      deployServerClient.cancelQueuedDeploy(jobId);

  Future<void> cancelOngoingDeploy() =>
      deployServerClient.cancelOngoingDeploy();

  Future<void> reorderQueuedDeploy({
    required String jobId,
    required int toIndex,
  }) {
    return deployServerClient.reorderQueuedDeploy(
      jobId: jobId,
      toIndex: toIndex,
    );
  }

  void close() {
    stopListening();
    unawaited(_localRunRegistry.close());
    unawaited(_jobUpdatesController.close());
    deployServerClient.close();
  }
}
