import 'dart:io';

/// Restarts the workbench daemon once a restart would interrupt nothing: no
/// deploy is ongoing or waiting, no debug run is starting, and no commit the
/// phone asked for is running.
///
/// Work that begins while this is scheduled just postpones the restart. The
/// daemon never exits into code that does not compile: the restart is dropped
/// instead, and has to be asked for again.
class DaemonRestartAfterQueue({
  required final bool Function() isIdle,

  /// Why the daemon would not start again, or null when it would.
  required final Future<String?> Function() compileProblem,
  required final void Function() restartDaemon,
}) {
  var scheduled = false;
  Future<DaemonRestartAttempt>? _attemptUnderWay;

  /// Arms the restart, and begins it at once when [isIdle] already holds.
  Future<DaemonRestartAttempt> enqueue() {
    scheduled = true;
    return _restartIfIdle();
  }

  void becameIdle() {
    _restartIfIdle();
  }

  Future<DaemonRestartAttempt> _restartIfIdle() {
    final attemptUnderWay = _attemptUnderWay;
    if (attemptUnderWay != null) return attemptUnderWay;
    if (!scheduled || !isIdle()) {
      return Future.value(const DaemonRestartAttempt());
    }
    return _attemptUnderWay = _compileThenRestart().whenComplete(
      () => _attemptUnderWay = null,
    );
  }

  Future<DaemonRestartAttempt> _compileThenRestart() async {
    final String? problem = await compileProblem();
    if (problem != null) {
      scheduled = false;
      stdout.writeln(
        'Not restarting the daemon, its code does not compile:\n$problem',
      );
      return DaemonRestartAttempt(compileProblem: problem);
    }
    // Work may have begun during the compile.
    if (!isIdle()) return const DaemonRestartAttempt();
    scheduled = false;
    restartDaemon();
    return const DaemonRestartAttempt(isRestarting: true);
  }
}

/// What came of asking for a restart now: it began, it was refused for
/// [compileProblem], or else it waits for the daemon to be idle.
class const DaemonRestartAttempt({
  final bool isRestarting = false,
  final String? compileProblem,
});
