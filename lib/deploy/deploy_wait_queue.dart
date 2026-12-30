import 'dart:async';

import 'deploy_job.dart';
import 'deploy_platform.dart';

/// Deploys waiting to begin, in order. A held one lets those after it pass.
class DeployWaitQueue({final void Function()? onQueueChanged}) {
  final List<DeployJob> _jobs = [];
  final _updates = StreamController<List<DeployJob>>.broadcast();

  List<DeployJob> get jobs => List.unmodifiable(_jobs);
  Stream<List<DeployJob>> get updates => _updates.stream;
  bool get isEmpty => _jobs.isEmpty;
  bool get isNotEmpty => _jobs.isNotEmpty;

  static const _bulkPriorityAfter = Duration(minutes: 3);

  void enqueue(DeployJob job) {
    final index = job.asDeploy.batchId == null
        ? _interactiveInsertionIndex(job.createdAt)
        : _jobs.length;
    _jobs.insert(index, job);
    _emit();
  }

  /// Give a queued bulk target the turn a fresh individual request would get.
  /// Its original job and agent hold travel with it.
  void promoteBulkJob(DeployJob job, DateTime now) {
    if (job.asDeploy.batchId == null) return;
    final fromIndex = _jobs.indexOf(job);
    final toIndex = _interactiveInsertionIndex(now);
    if (fromIndex < 0 || job.queuePositionExplicit) return;
    if (toIndex < fromIndex) {
      moveToIndex(jobId: job.jobId, toIndex: toIndex);
    } else {
      update(job.copyWith(queuePositionExplicit: true));
    }
  }

  int _interactiveInsertionIndex(DateTime now) {
    var index = _jobs.length;
    while (index > 0) {
      final preceding = _jobs[index - 1];
      if (preceding.queuePositionExplicit ||
          preceding.asDeploy.batchId == null ||
          now.difference(preceding.createdAt) >= _bulkPriorityAfter) {
        break;
      }
      index--;
    }
    return index;
  }

  /// Removes a waiting job. Returns false if [jobId] is not queued.
  bool cancel(String jobId) {
    final index = _jobs.indexWhere((job) => job.jobId == jobId);
    if (index < 0) return false;
    _jobs.removeAt(index);
    _emit();
    return true;
  }

  /// Moves [jobId] to [toIndex] (0 = next to run). Returns false if the job
  /// is not queued or [toIndex] is out of range.
  bool moveToIndex({required String jobId, required int toIndex}) {
    final fromIndex = _jobs.indexWhere((job) => job.jobId == jobId);
    if (fromIndex < 0) return false;
    if (toIndex < 0 || toIndex >= _jobs.length) return false;
    if (fromIndex == toIndex) return true;
    final job = _jobs.removeAt(fromIndex);
    _jobs.insert(toIndex, job.copyWith(queuePositionExplicit: true));
    _emit();
    return true;
  }

  bool get hasOneThatMayBegin => _jobs.any((job) => !job.isHeld);

  /// Takes out the first job that is not held.
  DeployJob? takeNext() {
    final int index = _jobs.indexWhere((job) => !job.isHeld);
    if (index < 0) return null;
    final next = _jobs.removeAt(index);
    _emit();
    return next;
  }

  /// Puts [job] in the place of the one with its id, unless that has left the
  /// queue.
  void update(DeployJob job) {
    final int index = _jobs.indexWhere((queued) => queued.jobId == job.jobId);
    if (index < 0) return;
    _jobs[index] = job;
    _emit();
  }

  /// Puts [jobs], kept from before a restart, ahead of any that were asked for
  /// since. A target asked for again keeps the newer request.
  void restore(Iterable<DeployJob> jobs) {
    _jobs.insertAll(0, [
      for (final job in jobs)
        if (findSameTarget(projectId: job.projectId, platform: job.platform) ==
            null)
          job,
    ]);
    _emit();
  }

  DeployJob? findSameTarget({
    required String projectId,
    required DeployPlatform platform,
  }) {
    for (final job in _jobs) {
      if (job.projectId == projectId && job.platform == platform) return job;
    }
    return null;
  }

  DeployJob? jobById(String jobId) {
    for (final job in _jobs) {
      if (job.jobId == jobId) return job;
    }
    return null;
  }

  Future<void> dispose() => _updates.close();

  void _emit() {
    if (!_updates.isClosed) {
      _updates.add(List.unmodifiable(_jobs));
    }
    onQueueChanged?.call();
  }
}
