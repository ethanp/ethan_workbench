import 'dart:async';
import 'dart:math';


import 'deploy_job.dart';
import 'deploy_platform.dart';

/// Deploys waiting to begin, in the order they are to. One that may not begin
/// yet lets those after it pass.
///
/// A deploy someone waits on goes ahead of background ones, but while both
/// wait, one start in four is background.
class DeployWaitQueue({final void Function()? onQueueChanged}) {
  static const _waitedOnStartsPerBackgroundStart = 3;

  final List<DeployJob> _jobs = [];
  final _updates = StreamController<List<DeployJob>>.broadcast();

  /// Starts of waited-on deploys since a background one, while one waited.
  var _startsPassingBackground = 0;

  List<DeployJob> get jobs {
    final List<DeployJob> inOrder = [..._jobs];
    if (_backgroundIsOwed) {
      final int owed = inOrder.indexWhere(
        (job) => job.isBackground && !job.isHeld,
      );
      final int behindMovedUp =
          inOrder.lastIndexWhere((job) => job.queuePositionExplicit) + 1;
      if (owed > behindMovedUp) {
        inOrder.insert(behindMovedUp, inOrder.removeAt(owed));
      }
    }
    return List.unmodifiable(inOrder);
  }

  Stream<List<DeployJob>> get updates => _updates.stream;
  bool get isEmpty => _jobs.isEmpty;
  bool get isNotEmpty => _jobs.isNotEmpty;

  bool get _backgroundIsOwed =>
      _startsPassingBackground >= _waitedOnStartsPerBackgroundStart;

  void enqueue(DeployJob job) {
    _place(job);
    _emit();
  }

  void _place(DeployJob job) {
    _jobs.insert(job.isBackground ? _jobs.length : _behindWaitedOn, job);
  }

  /// Where a new waited-on deploy goes: ahead of the background ones, though
  /// never ahead of one moved up by hand.
  int get _behindWaitedOn {
    final int lastMovedUp = _jobs.lastIndexWhere(
      (job) => job.queuePositionExplicit,
    );
    final int background = _jobs.indexWhere(
      (job) => job.isBackground,
      lastMovedUp + 1,
    );
    return background < 0 ? _jobs.length : background;
  }

  /// Someone asked for this background target by itself: it takes the turn a
  /// new request would, unless it is already ahead of that. Its job, batch and
  /// agent hold stay.
  void promote(String jobId) {
    final int index = _jobs.indexWhere((job) => job.jobId == jobId);
    if (index < 0 || !_jobs[index].isBackground) return;
    final DeployJob promoted = _jobs
        .removeAt(index)
        .copyWith(isBackground: false);
    _jobs.insert(min(index, _behindWaitedOn), promoted);
    _emit();
  }

  /// Removes a waiting job. Returns false if [jobId] is not queued.
  bool cancel(String jobId) {
    final index = _jobs.indexWhere((job) => job.jobId == jobId);
    if (index < 0) return false;
    _jobs.removeAt(index);
    _emit();
    return true;
  }

  /// Moves [jobId] to [toIndex] of [jobs] (0 = next to run). Returns false if
  /// the job is not queued or [toIndex] is out of range.
  bool moveToIndex({required String jobId, required int toIndex}) {
    final List<DeployJob> inOrder = [...jobs];
    final int fromIndex = inOrder.indexWhere((job) => job.jobId == jobId);
    if (fromIndex < 0) return false;
    if (toIndex < 0 || toIndex >= inOrder.length) return false;
    if (fromIndex == toIndex) return true;
    final DeployJob job = inOrder.removeAt(fromIndex);
    inOrder.insert(
      toIndex,
      job.copyWith(queuePositionExplicit: toIndex < fromIndex),
    );
    _jobs
      ..clear()
      ..addAll(inOrder);
    _emit();
    return true;
  }

  bool get hasOneThatMayBegin => _jobs.any((job) => !job.isHeld);

  /// The job whose turn it is among those [mayBegin] accepts.
  DeployJob? nextToBegin(bool Function(DeployJob job) mayBegin) {
    final List<DeployJob> ready = jobs.where(mayBegin).toList();
    if (_backgroundIsOwed) {
      // The one owed may be locked; any other background deploy settles it.
      for (final job in ready) {
        if (job.isBackground || job.queuePositionExplicit) return job;
      }
    }
    return ready.firstOrNull;
  }

  /// Takes out the job that is beginning, and counts its start.
  void begin(String jobId) {
    final int index = _jobs.indexWhere((job) => job.jobId == jobId);
    if (index < 0) return;
    if (_jobs.removeAt(index).isBackground) {
      _startsPassingBackground = 0;
    } else {
      _startsPassingBackground++;
    }
    _emit();
  }

  /// Puts [job] in the place of the one with its id, unless that has left the
  /// queue.
  void update(DeployJob job) {
    final int index = _jobs.indexWhere((queued) => queued.jobId == job.jobId);
    if (index < 0) return;
    _jobs[index] = job;
    _emit();
  }

  /// Puts [kept], from before a restart, back in their order, and those asked
  /// for since behind them by the rules for a new request. A target asked for
  /// again keeps the newer request.
  void restore(Iterable<DeployJob> kept) {
    final List<DeployJob> askedSince = [..._jobs];
    _jobs
      ..clear()
      ..addAll([
        for (final job in kept)
          if (!askedSince.any(
            (newer) =>
                newer.projectId == job.projectId &&
                newer.platform == job.platform,
          ))
            job,
      ]);
    askedSince.forEach(_place);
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
    // Nothing is passed over once no background deploy is left waiting.
    if (!_jobs.any((job) => job.isBackground && !job.isHeld)) {
      _startsPassingBackground = 0;
    }
    if (!_updates.isClosed) {
      _updates.add(jobs);
    }
    onQueueChanged?.call();
  }
}
