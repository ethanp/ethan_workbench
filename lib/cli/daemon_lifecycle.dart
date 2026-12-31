import 'dart:convert';

import '../server/daemon_code.dart';
import 'daemon_launch_agent.dart';
import 'workbench_daemon_client.dart';

/// Starting, stopping, and restarting the workbench daemon.
class DaemonLifecycle({
  required final WorkbenchDaemonClient daemonClient,
  required final DaemonLaunchAgent launchAgent,
  required final void Function(String line) writeLine,
}) {
  static const usage =
      'Usage: workbench daemon start|stop|restart|status|install';

  Future<void> run(List<String> arguments) async {
    switch (arguments.firstOrNull) {
      case 'install':
        launchAgent.install();
        writeLine('Wrote ${launchAgent.plistFile.path}');
      case 'start':
        await start();
      case 'stop':
        await stop();
      case 'restart':
        await restart();
      case 'status':
        await status();
      default:
        throw const CommandFailure(usage);
    }
  }

  Future<void> status() async {
    if (!await daemonClient.isHealthy) {
      throw const CommandFailure('not running');
    }
    final response = await daemonClient.get('/health');
    final payload = jsonDecode(response.body) as Map<String, dynamic>;
    final restartNote = payload['restartAfterQueue'] == true
        ? ' (restart after queue)'
        : '';
    writeLine('running ${daemonClient.baseUrl}$restartNote');
  }

  Future<void> start() async {
    if (await daemonClient.isHealthy) {
      writeLine('Workbench daemon already running on ${daemonClient.baseUrl}');
      return;
    }
    await _compile();
    final launchctlError = launchAgent.start();
    if (launchctlError != null) {
      throw CommandFailure(
        'launchctl could not start ${DaemonLaunchAgent.label}: $launchctlError',
      );
    }
    for (var attempt = 0; attempt < 80; attempt++) {
      if (await daemonClient.isHealthy) {
        writeLine('Workbench daemon listening on ${daemonClient.baseUrl}');
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    throw CommandFailure(
      'Daemon did not become healthy at ${daemonClient.baseUrl}',
    );
  }

  Future<void> stop() async {
    await launchAgent.stop();
    if (await daemonClient.isHealthy) {
      launchAgent.killStrayDaemonListeners(daemonClient.port);
    }
    if (await daemonClient.isHealthy) {
      throw CommandFailure(
        'Daemon still listening on ${daemonClient.baseUrl}. '
        'Stop the process that owns port ${daemonClient.port}.',
      );
    }
    writeLine('Workbench daemon stopped');
  }

  /// Asks the daemon to exit once no deploy is left and no debug run is
  /// starting; the LaunchAgent then brings it back with new code. Fails, and
  /// leaves it running, when that code does not compile.
  Future<void> restart() async {
    if (!await daemonClient.isHealthy) {
      await start();
      return;
    }
    // Before the daemon exits, so that it is not down while the new one
    // compiles, and stays up when that does not compile.
    await _compile();
    final response = await daemonClient.post('/daemon/restart');
    final payload = jsonDecode(response.body) as Map<String, dynamic>;
    if (payload['compileProblem'] case final String problem) {
      throw CommandFailure(
        'Daemon not restarted, its code does not compile:\n$problem',
      );
    }
    if (payload['beganImmediately'] != true) {
      writeLine(
        'Daemon restart scheduled for when no deploy is left and no debug run '
        'is starting '
        '(waiting=${payload['waitingJobCount']} '
        'active=${payload['activeJobId'] ?? 'none'})',
      );
      return;
    }
    writeLine('Daemon restarting now');
    await _waitUntilStopped();
    await start();
  }

  Future<void> _compile() async {
    final String? compileError = await DaemonCode(
      launchAgent.workbenchPackage.root.path,
    ).compileProblem(onCompilerLine: writeLine);
    if (compileError != null) {
      throw CommandFailure('The daemon did not compile:\n$compileError');
    }
  }

  Future<void> _waitUntilStopped() async {
    for (var attempt = 0; attempt < 40; attempt++) {
      if (!await daemonClient.isHealthy) return;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }
}
