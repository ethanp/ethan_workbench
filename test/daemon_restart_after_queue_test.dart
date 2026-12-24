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

  test('restarts immediately when the queue is already idle', () {
    var restartCount = 0;
    final restartAfterQueue = DaemonRestartAfterQueue(
      isIdle: () => true,
      restartDaemon: () => restartCount++,
    );

    expect(restartAfterQueue.enqueue(), isTrue);
    expect(restartCount, 1);
    expect(restartAfterQueue.scheduled, isFalse);
  });

  test('waits for idle, then a later becameIdle restarts once', () {
    var idle = false;
    var restartCount = 0;
    final restartAfterQueue = DaemonRestartAfterQueue(
      isIdle: () => idle,
      restartDaemon: () => restartCount++,
    );

    expect(restartAfterQueue.enqueue(), isFalse);
    expect(restartAfterQueue.scheduled, isTrue);
    expect(restartCount, 0);

    restartAfterQueue.becameIdle();
    expect(restartCount, 0);

    idle = true;
    restartAfterQueue.becameIdle();
    expect(restartCount, 1);
    expect(restartAfterQueue.scheduled, isFalse);

    restartAfterQueue.becameIdle();
    expect(restartCount, 1);
  });
}
