import 'dart:async';

import 'package:ethan_utils/ethan_utils.dart';

import '../deploy/deploy_duration_estimate.dart';
import '../deploy/deploy_job.dart';
import '../deploy/deploy_trigger.dart';
import '../phone/deploy_http_client.dart';

const _log = ELogger('ActiveDeployWatch');

/// Tracks the active deploy and FIFO wait queue for banner + queue panel.
class ActiveDeployWatch({
  required final DeployTrigger trigger,
  required final void Function() onActiveDeployChanged,

  /// Fired once per job when it first reaches a terminal status.
  final void Function(DeployJob job)? onDeployFinished,
}) {
  DeployJob? ongoing;
  List<DeployJob> waiting = const [];
  bool restartAfterQueue = false;

  /// Median successful duration for [ongoing]'s project/platform, when known.
  Duration? ongoingTypicalDuration;

  /// Median time of each stage for [ongoing]'s project/platform; empty until
  /// stage times have been recorded for it.
  Map<String, Duration> ongoingTypicalStageDurations = const {};

  Timer? _poll;
  var _refreshInFlight = false;
  StreamSubscription<DeployJob>? _jobSubscription;
  StreamSubscription<List<DeployJob>>? _queueSubscription;
  String? _typicalDurationCacheKey;
  String? _finishedJobId;

  bool get hasQueuePanelContent =>
      ongoing != null || waiting.isNotEmpty || restartAfterQueue;

  /// Remaining wall time vs typical successful runs; null if no baseline yet.
  Duration? get ongoingRemainingEstimate {
    final job = ongoing;
    if (job == null) return null;
    final Duration? remainingFromStages =
        DeployDurationEstimate.remainingFromStages(
          job: job,
          typicalStageDurations: ongoingTypicalStageDurations,
        );
    if (remainingFromStages != null) return remainingFromStages;
    final typical = ongoingTypicalDuration;
    if (typical == null) return null;
    return DeployDurationEstimate.remaining(
      typical: typical,
      startedAt: job.runStartedAt,
    );
  }

  void start() {
    final jobUpdates = trigger.jobUpdates;
    if (jobUpdates != null) {
      _log.log('listening to jobUpdates + poll fallback');
      _jobSubscription = jobUpdates.listen(_setNowJobFromStream);
    } else {
      _log.log('no jobUpdates — polling fetchActiveJob every 2s');
    }
    final queueUpdates = trigger.queueUpdates;
    if (queueUpdates != null) {
      _queueSubscription = queueUpdates.listen(_replaceWaitingFromStream);
    }
    // Always poll: phone SSE can stall even when a stream is wired.
    _poll ??= Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(refresh()),
    );
    unawaited(refresh());
  }

  void _setNowJobFromStream(DeployJob job) {
    if (job.status.isWaiting) return;
    final previous = ongoing;
    ongoing = job.status.isTerminal ? null : job;
    if (ongoing == null) {
      ongoingTypicalDuration = null;
      _typicalDurationCacheKey = null;
    } else {
      unawaited(_ensureTypicalDuration(ongoing!));
    }
    _notifyIfFinished(job);
    if (_sameQueueChrome(previous, ongoing)) return;
    _log.log(
      'stream update was=${previous?.debugSummary ?? 'none'} '
      'now=${ongoing?.debugSummary ?? 'none'}',
    );
    onActiveDeployChanged();
  }

  void _notifyIfFinished(DeployJob job) {
    if (!job.status.isTerminal) return;
    if (_finishedJobId == job.jobId) return;
    _finishedJobId = job.jobId;
    onDeployFinished?.call(job);
  }

  Future<void> _notifyFinishedFromRefresh(String jobId) async {
    try {
      _notifyIfFinished(await trigger.fetchJob(jobId));
    } catch (error, stackTrace) {
      _log.warn('fetch finished job $jobId failed', error, stackTrace);
    }
  }

  void _replaceWaitingFromStream(List<DeployJob> jobs) {
    waiting = List.unmodifiable(jobs);
    onActiveDeployChanged();
  }

  void remember(DeployJob job) {
    if (job.status.isWaiting) return;
    ongoing = job.status.isTerminal ? null : job;
    if (ongoing == null) {
      ongoingTypicalDuration = null;
      _typicalDurationCacheKey = null;
    } else {
      unawaited(_ensureTypicalDuration(ongoing!));
    }
    _log.log('remember ${ongoing?.debugSummary ?? 'none'}');
    onActiveDeployChanged();
  }

  DeployJob? forProject(String projectId) {
    final job = ongoing;
    if (job == null || job.projectId != projectId) return null;
    return job;
  }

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

  Future<void> refresh() async {
    if (_refreshInFlight) return;
    _refreshInFlight = true;
    try {
      final previousOngoing = ongoing;
      final job = await trigger.fetchActiveJob();
      final next = job != null && !job.status.isTerminal ? job : null;
      final queue = await trigger.fetchDeployQueue();
      final waitingChanged =
          !_sameWaitingJobs(waiting, queue.waiting) ||
          restartAfterQueue != queue.restartAfterQueue;
      final was = previousOngoing?.debugSummary ?? 'none';
      final now = next?.debugSummary ?? 'none';
      ongoing = next;
      waiting = List.unmodifiable(queue.waiting);
      restartAfterQueue = queue.restartAfterQueue;
      if (next == null) {
        ongoingTypicalDuration = null;
        ongoingTypicalStageDurations = const {};
        _typicalDurationCacheKey = null;
      } else {
        unawaited(_ensureTypicalDuration(next));
      }
      if (was != now) {
        _log.log('refresh $was → $now waiting=${queue.waiting.length}');
      }
      if (previousOngoing != null && previousOngoing.jobId != next?.jobId) {
        unawaited(_notifyFinishedFromRefresh(previousOngoing.jobId));
      }
      if (_sameQueueChrome(previousOngoing, next) && !waitingChanged) return;
      onActiveDeployChanged();
    } on ServerRequestException catch (error) {
      _log.warn('refresh failed: ${error.message}', error);
      if (error.isUnauthorized) {
        _poll?.cancel();
        await trigger.onUnauthorized?.call();
        return;
      }
      // Transient errors: keep the last known banner / queue.
    } on TimeoutException catch (error, stackTrace) {
      _log.warn('status poll timed out', error, stackTrace);
    } catch (error, stackTrace) {
      _log.warn('refresh failed', error, stackTrace);
    } finally {
      _refreshInFlight = false;
    }
  }

  Future<void> _ensureTypicalDuration(DeployJob job) async {
    if (job.asDeploy.installStep.existingBuild) {
      ongoingTypicalDuration = null;
      ongoingTypicalStageDurations = const {};
      _typicalDurationCacheKey =
          '${job.projectId}:${job.platform.name}:existingBuild';
      return;
    }
    final cacheKey = '${job.projectId}:${job.platform.name}:${job.force}';
    if (cacheKey == _typicalDurationCacheKey) return;
    try {
      final runs = await trigger.listDeployHistory();
      ongoingTypicalDuration = DeployDurationEstimate.medianSuccessful(
        runs: runs,
        projectId: job.projectId,
        platform: job.platform,
        force: job.force,
      );
      ongoingTypicalStageDurations =
          DeployDurationEstimate.typicalStageDurations(
            runs: runs,
            projectId: job.projectId,
            platform: job.platform,
            force: job.force,
          );
      _typicalDurationCacheKey = cacheKey;
      if (ongoing?.jobId == job.jobId) onActiveDeployChanged();
    } catch (error, stackTrace) {
      _log.warn('typical duration lookup failed', error, stackTrace);
    }
  }

  Future<void> cancelWaiting(String jobId) async {
    await trigger.cancelQueuedDeploy(jobId);
    await refresh();
  }

  Future<void> cancelOngoing() async {
    await trigger.cancelOngoingDeploy();
    await refresh();
  }

  Future<void> reorderWaiting({
    required String jobId,
    required int toIndex,
  }) async {
    await trigger.reorderQueuedDeploy(jobId: jobId, toIndex: toIndex);
    await refresh();
  }

  static bool _sameQueueChrome(DeployJob? left, DeployJob? right) {
    if (left == null || right == null) return left == right;
    return left.sameQueueChromeAs(right);
  }

  static bool _sameWaitingJobs(List<DeployJob> left, List<DeployJob> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index].jobId != right[index].jobId) return false;
      if (left[index].status != right[index].status) return false;
    }
    return true;
  }

  Future<void> dispose() async {
    _poll?.cancel();
    await _jobSubscription?.cancel();
    await _queueSubscription?.cancel();
  }
}
