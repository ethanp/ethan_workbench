/// Restarts the workbench daemon once a restart would interrupt nothing: no
/// deploy is ongoing or waiting, no debug run is starting, and no commit the
/// phone asked for is running.
///
/// Work that begins while this is scheduled just postpones the restart.
class DaemonRestartAfterQueue({
  required final bool Function() isIdle,
  required final void Function() restartDaemon,
}) {
  var scheduled = false;

  /// Arm the restart. Returns whether it began immediately because [isIdle]
  /// already held.
  bool enqueue() {
    scheduled = true;
    return _restartIfIdle();
  }

  void becameIdle() {
    _restartIfIdle();
  }

  bool _restartIfIdle() {
    if (!scheduled) return false;
    if (!isIdle()) return false;
    scheduled = false;
    restartDaemon();
    return true;
  }
}
