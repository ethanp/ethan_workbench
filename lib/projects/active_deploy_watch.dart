import 'dart:async';

import 'package:ethan_utils/ethan_utils.dart';

import '../deploy/deploy_duration_estimate.dart';
import '../deploy/deploy_errors.dart';
import '../deploy/deploy_job.dart';
import '../deploy/deploy_run_record.dart';
import '../deploy/deploy_trigger.dart';
import '../mac_status/mac_status_kind.dart';
import '../mac_status/one_read_at_a_time.dart';
import '../phone/server_request_exception.dart';

const _log = ELogger('ActiveDeployWatch');

/// Tracks the active deploy and FIFO wait queue for the project rows and the Deploys screen.
class ActiveDeployWatch({
  required final DeployTrigger trigger,
  required final void Function() onActiveDeployChanged,

  /// Fired once per job when it first reaches a terminal status.
  final void Function(DeployJob job)? onDeployFinished,
}) {
  List<DeployJob> _ongoingJobs = const [];
  List<DeployJob> get ongoingJobs => _ongoingJobs;
  DeployJob? get ongoing => _ongoingJobs.firstOrNull;

  /// Every deploy that has not begun, held ones included, in queue order.
  List<DeployJob> waiting = const [];
  bool restartAfterQueue = false;

  /// Past deploys that estimates are built from; empty until first loaded.
  List<DeployRunRecord> _deployHistory = const [];
  var _deployHistoryLoaded = false;
  var _deployHistoryLoadInFlight = false;

  StreamSubscription<void>? _statusChanges;
  late final _refreshing = OneReadAtATime(_readQueue);
  StreamSubscription<DeployJob>? _jobSubscription;
  StreamSubscription<List<DeployJob>>? _queueSubscription;
  final Set<String> _finishedJobIds = {};

  /// Left the queue, and not yet read as finished.
  final Set<String> _leftQueueJobIds = {};

  /// Those that begin once their turn comes.
  List<DeployJob> get upNext => waiting.whereL((job) => !job.isHeld);

  /// Those that wait for other sessions to finish first.
  List<DeployJob> get held => waiting.whereL((job) => job.isHeld);

  /// The ongoing deploy plus those waiting, held ones included.
  int get jobsInQueue => ongoingJobs.length + waiting.length;

  bool get hasQueueContent =>
      ongoing != null || waiting.isNotEmpty || restartAfterQueue;

  /// Remaining wall time vs typical successful runs; null if no baseline yet.
  /// Past a step's (or the run's) typical time it counts down to the longest
  /// time seen instead of stopping at zero.
  Duration? get ongoingRemainingEstimate {
    final job = ongoing;
    return job == null ? null : remainingEstimateFor(job);
  }

  Duration? remainingEstimateFor(DeployJob job) {
    if (job.asDeploy.installStep.existingBuild) return null;
    final stageSpreads = DeployDurationEstimate.stageSpreads(
      runs: _deployHistory,
      projectId: job.projectId,
      platform: job.platform,
      force: job.force,
    );
    final Duration? remainingFromStages =
        DeployDurationEstimate.remainingFromStages(
          job: job,
          now: trigger.statusUpdates.asOf,
          typicalStageDurations: {
            for (final entry in stageSpreads.entries)
              entry.key: entry.value.typical,
          },
          longestStageDurations: {
            for (final entry in stageSpreads.entries)
              entry.key: entry.value.longest,
          },
        );
    if (remainingFromStages != null) return remainingFromStages;
    final DurationSpread? wholeRunSpread = _wholeRunSpreadOf(job);
    if (wholeRunSpread == null) return null;
    return DeployDurationEstimate.remaining(
      typical: wholeRunSpread.typical,
      longest: wholeRunSpread.longest,
      startedAt: job.runStartedAt,
      now: trigger.statusUpdates.asOf,
    );
  }

  /// Shortest, typical and longest whole-run time for [job]: its own past
  /// successful deploys, else those of any app on its platform. Null for an
  /// install of an existing build, or with no successful deploy on the
  /// platform yet.
  DurationSpread? _wholeRunSpreadOf(DeployJob job) {
    if (job.asDeploy.installStep.existingBuild) return null;
    return DeployDurationEstimate.wholeRunSpreadWithPlatformFallback(
      runs: _deployHistory,
      projectId: job.projectId,
      platform: job.platform,
      force: job.force,
    );
  }

  /// Typical run time of each job up next by job id; jobs with no baseline
  /// are absent.
  Map<String, Duration> get waitingTypicalDurations => {
    for (final job in upNext)
      if (_wholeRunSpreadOf(job) != null)
        job.jobId: _wholeRunSpreadOf(job)!.typical,
  };

  /// Time left until all but the held deploys are done: the ongoing job's
  /// remaining time plus the typical time of each one up next. Null when nothing queued has
  /// an estimate.
  DeployQueueEstimate? get queueEstimate {
    if (ongoingJobs.length > 1) return null;
    var total = Duration.zero;
    var jobsEstimated = 0;
    final Duration? ongoingRemaining = ongoingRemainingEstimate;
    if (ongoingRemaining != null) {
      total += ongoingRemaining;
      jobsEstimated++;
    }
    for (final typical in waitingTypicalDurations.values) {
      total += typical;
      jobsEstimated++;
    }
    if (jobsEstimated == 0) return null;
    return DeployQueueEstimate(
      remaining: total,
      isPartial: jobsEstimated < (ongoing == null ? 0 : 1) + upNext.length,
    );
  }

  void start() {
    final jobUpdates = trigger.jobUpdates;
    if (jobUpdates != null) {
      _jobSubscription = jobUpdates.listen(_setNowJobFromStream);
    }
    final queueUpdates = trigger.queueUpdates;
    if (queueUpdates != null) {
      _queueSubscription = queueUpdates.listen(_replaceWaitingFromStream);
    }
    // Also where [jobUpdates] are wired, as they can stall.
    _statusChanges ??= trigger.statusUpdates
        .changes(
          {MacStatusKind.deployQueue},
          withDeployHistory: true,
          pollEvery: const Duration(seconds: 2),
        )
        .listen((_) => unawaited(refresh()));
    unawaited(refresh());
  }

  void _setNowJobFromStream(DeployJob job) {
    if (job.status.isWaiting) return;
    final previous = _ongoingJobs;
    _replaceOngoingJob(job);
    _notifyIfFinished(job);
    if (!_sameActiveJobs(previous, _ongoingJobs)) onActiveDeployChanged();
  }

  void _replaceOngoingJob(DeployJob job) {
    final wasPresent = _ongoingJobs.any((active) => active.jobId == job.jobId);
    _ongoingJobs = List.unmodifiable([
      for (final active in _ongoingJobs)
        if (active.jobId != job.jobId)
          active
        else if (!job.status.isTerminal)
          job,
      if (!wasPresent && !job.status.isTerminal) job,
    ]);
  }

  void _notifyIfFinished(DeployJob job) {
    if (!job.status.isTerminal) return;
    if (!_finishedJobIds.add(job.jobId)) return;
    unawaited(_loadDeployHistory());
    onDeployFinished?.call(job);
  }

  /// One whose end is not recorded yet is asked about again with the next
  /// [refresh].
  Future<void> _notifyOnceFinished(String jobId) async {
    try {
      final DeployJob job = await trigger.fetchJob(jobId);
      if (!job.status.isTerminal) return;
      _leftQueueJobIds.remove(jobId);
      _notifyIfFinished(job);
    } on DeployJobNotFound {
      _leftQueueJobIds.remove(jobId);
    } catch (error, stackTrace) {
      _log.warn('fetch finished job $jobId failed', error, stackTrace);
    }
  }

  void _replaceWaitingFromStream(List<DeployJob> jobs) {
    waiting = List.unmodifiable(jobs);
    onActiveDeployChanged();
  }

  DeployJob? forProject(String projectId) =>
      ongoingJobs.where((job) => job.projectId == projectId).firstOrNull;

  DeployJob? waitingFor({
    required String projectId,
    required String platformName,
  }) {
    for (final job in waiting) {
      if (job.projectId == projectId && job.platform.name == platformName) {
        return job;
      }
    }
    return null;
  }

  Future<void> refresh() => _refreshing();

  Future<void> _readQueue() async {
    try {
      final previousOngoing = _ongoingJobs;
      final queue = await trigger.fetchDeployQueue();
      final active = queue.active;
      if (active == null) {
        final job = await trigger.fetchActiveJob();
        _ongoingJobs = job != null && !job.status.isTerminal ? [job] : const [];
      } else {
        _ongoingJobs = List.unmodifiable(active);
      }
      final waitingChanged =
          !_sameWaitingJobs(waiting, queue.waiting) ||
          restartAfterQueue != queue.restartAfterQueue;
      waiting = List.unmodifiable(queue.waiting);
      restartAfterQueue = queue.restartAfterQueue;
      if (!_deployHistoryLoaded) unawaited(_loadDeployHistory());
      for (final job in previousOngoing) {
        if (!_ongoingJobs.any((active) => active.jobId == job.jobId) &&
            !_finishedJobIds.contains(job.jobId)) {
          _leftQueueJobIds.add(job.jobId);
        }
      }
      for (final jobId in _leftQueueJobIds) {
        unawaited(_notifyOnceFinished(jobId));
      }
      if (_sameActiveJobs(previousOngoing, _ongoingJobs) && !waitingChanged) {
        return;
      }
      onActiveDeployChanged();
    } on ServerRequestException catch (error) {
      _log.warn('refresh failed: ${error.message}', error);
      // Transient errors: keep the last known deploy / queue.
    } catch (error, stackTrace) {
      _log.warn('refresh failed', error, stackTrace);
    }
  }

  Future<void> _loadDeployHistory() async {
    if (_deployHistoryLoadInFlight) return;
    _deployHistoryLoadInFlight = true;
    try {
      _deployHistory = await trigger.listDeployHistory();
      _deployHistoryLoaded = true;
      onActiveDeployChanged();
    } catch (error, stackTrace) {
      _log.warn('deploy history lookup failed', error, stackTrace);
    } finally {
      _deployHistoryLoadInFlight = false;
    }
  }

  Future<void> cancelWaiting(String jobId) async {
    await trigger.cancelQueuedDeploy(jobId);
    await refresh();
  }

  Future<void> startHeldDeploy(String jobId) async {
    await trigger.startHeldDeploy(jobId);
    await refresh();
  }

  Future<void> cancelOngoing([String? jobId]) async {
    final cancelJob = trigger.cancelDeployJob;
    if (jobId != null && cancelJob != null) {
      await cancelJob(jobId);
    } else if (jobId == null || jobId == ongoing?.jobId) {
      await trigger.cancelOngoingDeploy();
    }
    await refresh();
  }

  /// Puts [job] where [target] is among the ones up next.
  Future<void> moveUpNext(DeployJob job, {required DeployJob target}) async {
    await trigger.reorderQueuedDeploy(
      jobId: job.jobId,
      toIndex: waiting.indexWhere((other) => other.jobId == target.jobId),
    );
    await refresh();
  }

  static bool _sameActiveJobs(List<DeployJob> left, List<DeployJob> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (!left[index].sameQueueChromeAs(right[index])) return false;
    }
    return true;
  }

  static bool _sameWaitingJobs(List<DeployJob> left, List<DeployJob> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index].jobId != right[index].jobId) return false;
      if (left[index].status != right[index].status) return false;
      if (left[index].hold?.caption != right[index].hold?.caption) return false;
      if (left[index].waitingFor != right[index].waitingFor) {
        return false;
      }
    }
    return true;
  }

  Future<void> dispose() async {
    await _statusChanges?.cancel();
    await _jobSubscription?.cancel();
    await _queueSubscription?.cancel();
  }
}
