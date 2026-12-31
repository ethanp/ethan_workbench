import 'package:workbench/deploy/deploy.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy_wait_queue.dart';
import 'package:flutter_test/flutter_test.dart';

DeployJob _waitingJob(String id, {String? batchId, DateTime? createdAt}) {
  return DeployJob(
    jobId: id,
    projectId: id,
    projectName: id,
    platform: DeployPlatform.macos,
    force: false,
    status: DeployJobStatus.waiting,
    log: '',
    deploy: Deploy.full(platform: DeployPlatform.macos, batchId: batchId),
    isBackground: batchId != null,
    createdAt: createdAt ?? DateTime(2026, 1, 1),
  );
}

List<String> _ids(DeployWaitQueue queue) => [
  for (final job in queue.jobs) job.jobId,
];

String? _beginNext(
  DeployWaitQueue queue, {
  bool Function(DeployJob job)? mayBegin,
}) {
  final DeployJob? next = queue.nextToBegin(mayBegin ?? (job) => !job.isHeld);
  if (next != null) queue.begin(next.jobId);
  return next?.jobId;
}

void main() {
  test('a late request passes a background batch however old', () {
    final queue = DeployWaitQueue()
      ..enqueue(
        _waitingJob('books', batchId: 'fleet', createdAt: DateTime(2025)),
      )
      ..enqueue(_waitingJob('health', batchId: 'fleet'))
      ..enqueue(_waitingJob('first request'))
      ..enqueue(_waitingJob('second request'));

    expect(_ids(queue), ['first request', 'second request', 'books', 'health']);
  });

  test('neither class starves the other', () {
    final queue = DeployWaitQueue()
      ..enqueue(_waitingJob('fleet 1', batchId: 'fleet'))
      ..enqueue(_waitingJob('fleet 2', batchId: 'fleet'));
    var requested = 0;
    final started = <String>[];
    for (var start = 0; start < 8; start++) {
      queue.enqueue(_waitingJob('request ${++requested}'));
      started.add(_beginNext(queue)!);
    }

    expect(started, [
      'request 1',
      'request 2',
      'request 3',
      'fleet 1',
      'request 4',
      'request 5',
      'request 6',
      'fleet 2',
    ]);
    // With one class left, it just runs.
    expect(_beginNext(queue), 'request 7');
  });

  test('a locked background deploy does not count as the background start', () {
    final queue = DeployWaitQueue()
      ..enqueue(_waitingJob('locked', batchId: 'fleet'))
      ..enqueue(_waitingJob('free', batchId: 'fleet'));
    for (final id in ['a', 'b', 'c', 'd']) {
      queue.enqueue(_waitingJob(id));
    }
    String? beginUnlocked() =>
        _beginNext(queue, mayBegin: (job) => job.jobId != 'locked');

    expect(
      [for (var start = 0; start < 5; start++) beginUnlocked()],
      ['a', 'b', 'c', 'free', 'd'],
    );
  });

  test('a job moved up by hand is not passed, one moved down is', () {
    final queue = DeployWaitQueue()
      ..enqueue(_waitingJob('request'))
      ..enqueue(_waitingJob('fleet 1', batchId: 'fleet'))
      ..enqueue(_waitingJob('fleet 2', batchId: 'fleet'))
      ..moveToIndex(jobId: 'fleet 2', toIndex: 0)
      ..enqueue(_waitingJob('later'));
    expect(_ids(queue), ['fleet 2', 'request', 'later', 'fleet 1']);

    queue
      ..moveToIndex(jobId: 'fleet 2', toIndex: 3)
      ..enqueue(_waitingJob('latest'));
    expect(_ids(queue), ['request', 'later', 'latest', 'fleet 1', 'fleet 2']);
  });

  test('a promoted job keeps its turn and batch identity across restore', () {
    final queue = DeployWaitQueue()
      ..enqueue(_waitingJob('bulk', batchId: 'fleet'))
      ..enqueue(_waitingJob('promoted', batchId: 'fleet'))
      ..promote('promoted');

    final restored = DeployWaitQueue()
      ..enqueue(_waitingJob('asked during restore'))
      ..restore(queue.jobs.map((job) => DeployJob.fromJson(job.toJson())));
    expect(_ids(restored), ['promoted', 'asked during restore', 'bulk']);
    expect(restored.jobs.first.asDeploy.batchId, 'fleet');
    expect(restored.jobs.last.isBackground, isTrue);
  });

  test('moveToIndex puts a later job first in line', () {
    final queue = DeployWaitQueue();
    queue
      ..enqueue(_waitingJob('alpha'))
      ..enqueue(_waitingJob('beta'))
      ..enqueue(_waitingJob('gamma'));

    expect(queue.moveToIndex(jobId: 'gamma', toIndex: 0), isTrue);
    expect(queue.jobs.map((job) => job.jobId), ['gamma', 'alpha', 'beta']);
    expect(_beginNext(queue), 'gamma');
  });

  test('moveToIndex no-ops when the job is already at toIndex', () {
    final queue = DeployWaitQueue();
    queue
      ..enqueue(_waitingJob('alpha'))
      ..enqueue(_waitingJob('beta'));

    expect(queue.moveToIndex(jobId: 'beta', toIndex: 1), isTrue);
    expect(queue.jobs.map((job) => job.jobId), ['alpha', 'beta']);
  });

  test('moveToIndex returns false for a missing job or bad index', () {
    final queue = DeployWaitQueue();
    queue
      ..enqueue(_waitingJob('alpha'))
      ..enqueue(_waitingJob('beta'));

    expect(queue.moveToIndex(jobId: 'missing', toIndex: 0), isFalse);
    expect(queue.moveToIndex(jobId: 'alpha', toIndex: -1), isFalse);
    expect(queue.moveToIndex(jobId: 'alpha', toIndex: 2), isFalse);
    expect(queue.jobs.map((job) => job.jobId), ['alpha', 'beta']);
  });
}
