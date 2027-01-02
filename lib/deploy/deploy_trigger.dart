import '../dashboard/dashboard_report.dart';
import '../agents/agent_work.dart';
import '../backups/backup_report.dart';
import '../checks/slow_checks.dart';
import '../feedback/feedback_deploy_evidence.dart';
import '../plans/implementation_plan.dart';
import '../projects/source_changes_progress.dart';
import '../projects/source_repos.dart';
import '../projects/workbench_project.dart';
import '../factory/factory_report.dart';
import '../factory/factory_timeline_record.dart';
import '../factory/release_train.dart';
import '../idle_cycle/idle_cycles_status.dart';
import '../hand_over/held_checkout.dart';
import 'deploy.dart';
import 'deploy_job.dart';
import 'deploy_platform.dart';
import 'deploy_queue.dart';
import 'deploy_run_record.dart';

/// Shared entry point for the projects UI — phone (remote) or Mac (in-process).
class const DeployTrigger({
  required final Future<List<WorkbenchProject>> Function() listProjects,
  required final Future<List<WorkbenchProject>> Function({
    void Function(SourceChangesProgress progress)? onProgress,
  })
  evaluateSourceChanges,
  required final Future<DeployJob> Function({
    required String projectId,
    required Deploy deploy,
  })
  startDeploy,
  required final Future<DeployJob> Function(String jobId) fetchJob,
  required final Future<DeployJob?> Function() fetchActiveJob,

  /// One page of deploys, newest first: the newest of all, or of those that
  /// started before the given time.
  required final Future<List<DeployRunRecord>> Function({
    DateTime? startedBefore,
  })
  listDeployHistory,

  /// The repos to commit and read, for SOURCE, Commit all and Line age.
  required final SourceRepos sourceRepos,
  required final Future<BackupReport> Function() fetchBackupReport,
  required final Future<FactoryReport> Function() fetchFactoryReport,
  required final Future<ReleaseTrain> Function() fetchReleaseTrain,
  required final Future<List<TestRun>> Function() fetchTestRuns,
  required final Future<FactoryTimelineRecord> Function({
    required DateTime since,
  })
  fetchFactoryTimeline,
  final Future<DashboardReport> Function()? fetchDashboard,

  /// The idle cycles, and turning their switch on or off, which answers with
  /// how they then stand. Absent where neither is offered.
  final Future<IdleCyclesStatus> Function()? fetchIdleCycles,
  final Future<IdleCyclesStatus> Function(bool isOn)? switchIdleCycles,

  /// The checkouts whose uncommitted files the release train waits on, and
  /// handing one's files over to it. Absent where neither is offered.
  final Future<List<HeldCheckout>> Function()? fetchHeldCheckouts,
  final Future<void> Function(HeldCheckout checkout)? handOverCheckout,
  required final Future<void> Function() pauseFactory,
  required final Future<void> Function() resumeFactory,
  required final Future<void> Function({String? ownerId}) stopFactory,
  required final Future<OpenAgents> Function() fetchOpenAgents,
  final Future<List<ImplementationPlan>> Function()? fetchPlans,
  required final Future<SlowChecks> Function() fetchSlowChecks,
  final Future<List<FeedbackDeployEvidence>> Function(
    List<FeedbackDeployRequest> requests,
  )?
  fetchFeedbackDeployEvidence,
  required final Future<DeployQueue> Function() fetchDeployQueue,
  required final Future<void> Function(String jobId) cancelQueuedDeploy,
  required final Future<void> Function() cancelOngoingDeploy,
  final Future<void> Function(String jobId)? cancelDeployJob,
  required final Future<void> Function({
    required String jobId,
    required int toIndex,
  })
  reorderQueuedDeploy,

  /// Lets a held deploy begin without waiting for other sessions.
  required final Future<void> Function(String jobId) startHeldDeploy,

  /// Live job updates when available (Mac in-process, phone via SSE).
  /// Otherwise the UI polls [fetchActiveJob] / [fetchJob].
  final Stream<DeployJob>? jobUpdates,

  /// Live wait-queue snapshots when available (Mac in-process).
  /// Otherwise the UI polls [fetchDeployQueue].
  final Stream<List<DeployJob>>? queueUpdates,
  final Future<void> Function()? onUnauthorized,
  final Future<void> Function()? onSignOut,
  final bool showSignOut = false,
  final List<DeployPlatform> preferredPlatforms = DeployPlatform.targetOrder,
});
