import 'dart:async';
import 'dart:io';

import 'package:ethan_utils/headless.dart';

import '../agents/agents_at_work.dart';
import '../line_age/line_age_cache.dart';
import '../line_age/line_age_cache_persistence.dart';
import '../power/mac_power_monitor.dart';
import '../run/simulator_runtime_cleanup.dart';
import '../server/deploy_server.dart';
import '../server/listening_tcp_port.dart';
import '../server/server_endpoint.dart';
import '../server/workbench_loopback.dart';
import '../sync/installed_app_sqlite_copy_open_factory.dart';
import '../sync/synced_deploy_ledger.dart';

const _log = ELogger('WorkbenchDaemon');

/// Headless [DeployServer] — one listener on [serverPort].
class WorkbenchDaemonProcess() {
  static Future<void> runUntilSignal() async {
    if (await WorkbenchLoopback.isHealthy) {
      stdout.writeln(
        'Workbench daemon already running on $loopbackServerBaseUrl',
      );
      return;
    }

    final stopped = Completer<void>();
    SyncedDeployLedger? syncedDeployLedger;
    late final DeployServer deployServer;
    final powerMonitor = MacPowerMonitor();
    Future<void> requestStop() async {
      if (stopped.isCompleted) return;
      stdout.writeln('Stopping workbench daemon…');
      powerMonitor.dispose();
      await deployServer.dispose();
      await syncedDeployLedger?.dispose();
      stopped.complete();
    }

    deployServer = DeployServer(
      agentsAtWork: AgentsAtWork.onThisMac(),
      onExitRequested: () => unawaited(requestStop()),
      readPower: () => powerMonitor.latestReading,
      keepsMacLink: true,
    );
    LineAgeCache.instance.persistIn(LineAgeCachePersistence.ofThisMac);
    try {
      await deployServer.restoreLocalRun();
      await deployServer.start(takeOverOccupiedPort: false);
      // The daemon owns the ledger and its sync while it serves the port; the
      // Mac app then stays an HTTP client and never syncs the same file.
      syncedDeployLedger = await SyncedDeployLedger.attachTo(
        deployServer,
        openFactory: (databasePath) => InstalledAppSqliteCopyOpenFactory(
          path: databasePath,
          copiesRootPath:
              '${Platform.environment['HOME']}/Library/Application Support/'
              'com.ethan.workbench/daemon_sqlite',
        ),
      );
      await deployServer.restoreDeploySession();
    } on SocketException catch (error) {
      if (error.isAddressInUse) {
        stdout.writeln(
          'Port $serverPort is already in use. '
          'If that is the workbench daemon, it is already running.',
        );
        await deployServer.dispose();
        await syncedDeployLedger?.dispose();
        return;
      }
      rethrow;
    }

    const SimulatorRuntimeCleanup().runDaily();
    unawaited(powerMonitor.start());
    _log.log('Listening on $loopbackServerBaseUrl');
    stdout.writeln('Workbench daemon listening on $loopbackServerBaseUrl');

    ProcessSignal.sigint.watch().listen((_) => unawaited(requestStop()));
    ProcessSignal.sigterm.watch().listen((_) => unawaited(requestStop()));
    await stopped.future;
  }
}
