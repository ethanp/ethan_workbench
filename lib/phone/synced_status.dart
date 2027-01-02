import '../agents/agent_work.dart';
import '../backups/backup_report.dart';
import '../checks/slow_checks.dart';
import '../deploy/deploy_job.dart';
import '../deploy/deploy_queue.dart';
import '../deploy/deploy_run_record.dart';
import '../factory/factory_report.dart';
import '../factory/release_train.dart';
import '../hand_over/held_checkout.dart';
import '../mac_status/mac_status_kind.dart';
import '../plans/implementation_plan.dart';
import '../projects/source_repos_snapshot.dart';
import '../projects/workbench_project.dart';
import '../run/local_run_state.dart';
import '../version_skew/known_names.dart';
import '../version_skew/version_skew_watch.dart';
import '../version_skew/workbench_version.dart';
import 'synced_workbench_data.dart';

/// The Mac's status as the phone's own database holds it, which is the only
/// place the phone reads it from. Every read throws [NotSyncedYet] for what has
/// not come down.
class const SyncedStatus(final SyncedWorkbenchData _syncedData) {
  Future<PublishedStatus> _published(MacStatusKind kind) async =>
      await _syncedData.published(kind) ??
      (throw NotSyncedYet(isFirstSync: !_syncedData.hasSynced));

  Future<T> _read<T>(
    MacStatusKind kind,
    T Function(Map<String, dynamic> report) read,
  ) async => _readPublished(await _published(kind), read);

  T _readPublished<T>(
    PublishedStatus published,
    T Function(Map<String, dynamic> report) read,
  ) => VersionSkewWatch.ofThisApp.read(
    AnswerWriter.mac,
    () => read(published.report),
    writtenBy: WorkbenchVersion.writerOf(published.report),
  );

  Future<List<WorkbenchProject>> projects() async {
    final List<WorkbenchProject> projects = await _read(
      MacStatusKind.projects,
      (report) => (report['projects'] as List<dynamic>).readEach(
        WorkbenchProject.fromJson,
      ),
    );
    final icons = await _syncedData.projectIcons();
    return [
      for (final project in projects)
        project.copyWith(iconPngBytes: icons[project.projectId]),
    ];
  }

  Future<DeployQueue> deployQueue() async {
    final DeployQueue queue = await _read(
      MacStatusKind.deployQueue,
      DeployQueue.fromJson,
    );
    return DeployQueue(
      waiting: queue.waiting,
      active: queue.active ?? const [],
      restartAfterQueue: queue.restartAfterQueue,
    );
  }

  Future<List<DeployRunRecord>> deployHistory({DateTime? startedBefore}) async {
    final List<DeployRunRecord> runs = await _syncedData.deployHistory
        .listHistoryPage(startedBefore: startedBefore);
    if (runs.isEmpty && !_syncedData.hasSynced) {
      throw NotSyncedYet(isFirstSync: true);
    }
    return runs;
  }

  /// A finished deploy with its whole log. One that is not finished has the log
  /// as it was last recorded.
  Future<DeployJob> deployJob(String jobId) async {
    final DeployJob? recorded = await _syncedData.deployHistory.fetchJob(jobId);
    if (recorded != null && recorded.status.isTerminal) return recorded;
    if (await _syncedData.published(MacStatusKind.deployQueue) != null) {
      final DeployQueue queue = await deployQueue();
      for (final job in [...?queue.active, ...queue.waiting]) {
        if (job.jobId == jobId) return job.copyWith(log: recorded?.log);
      }
    }
    return recorded ??
        (throw NotSyncedYet(isFirstSync: !_syncedData.hasSynced));
  }

  Future<List<LocalRunState>> localRuns() => _read(
    MacStatusKind.localRuns,
    (report) =>
        (report['runs'] as List<dynamic>).readEach(LocalRunState.fromJson),
  );

  Future<OpenAgents> openAgents() =>
      _read(MacStatusKind.agents, OpenAgents.fromJson);

  Future<List<ImplementationPlan>> plans() => _read(
    MacStatusKind.plans,
    (report) => (report['plans'] as List<dynamic>).readEach(
      ImplementationPlan.fromJson,
    ),
  );

  Future<BackupReport> backupReport() =>
      _read(MacStatusKind.backups, BackupReport.fromJson);

  Future<SlowChecks> slowChecks() =>
      _read(MacStatusKind.slowChecks, SlowChecks.fromJson);

  Future<SourceReposSnapshot> repos() =>
      _read(MacStatusKind.repos, SourceReposSnapshot.fromJson);

  Future<ReleaseTrain> releaseTrain() =>
      _read(MacStatusKind.releaseTrain, ReleaseTrain.fromJson);

  Future<List<HeldCheckout>> heldCheckouts() => _read(
    MacStatusKind.heldCheckouts,
    (report) =>
        (report['checkouts'] as List<dynamic>).readEach(HeldCheckout.fromJson),
  );

  /// Without the vitals, which are not synced. The release train is published
  /// both inside this and, far more often, by itself: the newer one counts.
  Future<FactoryReport> factory() async {
    final PublishedStatus factory = await _published(MacStatusKind.factory);
    final PublishedStatus? train = await _syncedData.published(
      MacStatusKind.releaseTrain,
    );
    final FactoryReport report = _readPublished(
      factory,
      FactoryReport.fromJson,
    );
    return train != null && train.changedAt.isAfter(factory.changedAt)
        ? report.withReleaseTrain(_readPublished(train, ReleaseTrain.fromJson))
        : report;
  }
}
