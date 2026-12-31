import 'dart:async';

import 'package:workbench/run/local_run_state.dart';
import 'package:workbench/server/daemon_restart_after_queue.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  LocalRunState run(
    LocalRunStatus status, {
    bool ready = false,
    bool reattached = false,
  }) => LocalRunState(
    status: status,
    log: '',
    readyForKeyCommands: ready,
    reattached: reattached,
  );

  test('only a debug run still coming up holds a restart', () {
    expect(run(LocalRunStatus.starting).needsDaemonUntilUp, isTrue);
    expect(run(LocalRunStatus.running).needsDaemonUntilUp, isTrue);
    expect(
      run(LocalRunStatus.running, ready: true).needsDaemonUntilUp,
      isFalse,
    );
    // A run that could not be reattached never gets ready; it must not hold
    // the restart for good.
    expect(
      run(LocalRunStatus.running, reattached: true).needsDaemonUntilUp,
      isFalse,
    );
    expect(run(LocalRunStatus.failed).needsDaemonUntilUp, isFalse);
    expect(LocalRunState.idle.needsDaemonUntilUp, isFalse);
  });

  test('restarts immediately when the queue is already idle', () async {
    var restartCount = 0;
    final restartAfterQueue = DaemonRestartAfterQueue(
      isIdle: () => true,
      compileProblem: () async => null,
      restartDaemon: () => restartCount++,
    );

    expect((await restartAfterQueue.enqueue()).isRestarting, isTrue);
    expect(restartCount, 1);
    expect(restartAfterQueue.scheduled, isFalse);
  });

  test('waits for idle, then a later becameIdle restarts once', () async {
    var idle = false;
    var restartCount = 0;
    final restartAfterQueue = DaemonRestartAfterQueue(
      isIdle: () => idle,
      compileProblem: () async => null,
      restartDaemon: () => restartCount++,
    );

    expect((await restartAfterQueue.enqueue()).isRestarting, isFalse);
    expect(restartAfterQueue.scheduled, isTrue);

    restartAfterQueue.becameIdle();
    await pumpEventQueue();
    expect(restartCount, 0);

    idle = true;
    restartAfterQueue
      ..becameIdle()
      ..becameIdle();
    await pumpEventQueue();
    expect(restartCount, 1);
    expect(restartAfterQueue.scheduled, isFalse);
  });

  test('keeps running code that does not compile', () async {
    var restartCount = 0;
    final restartAfterQueue = DaemonRestartAfterQueue(
      isIdle: () => true,
      compileProblem: () async => 'Expected ;',
      restartDaemon: () => restartCount++,
    );

    expect((await restartAfterQueue.enqueue()).compileProblem, 'Expected ;');
    expect(restartCount, 0);
    expect(restartAfterQueue.scheduled, isFalse);
  });

  test('work begun during the compile postpones the restart', () async {
    var idle = true;
    var restartCount = 0;
    final compiled = Completer<String?>();
    final restartAfterQueue = DaemonRestartAfterQueue(
      isIdle: () => idle,
      compileProblem: () => compiled.future,
      restartDaemon: () => restartCount++,
    );

    final Future<DaemonRestartAttempt> attempt = restartAfterQueue.enqueue();
    idle = false;
    compiled.complete(null);

    expect((await attempt).isRestarting, isFalse);
    expect(restartCount, 0);
    expect(restartAfterQueue.scheduled, isTrue);
  });
}
