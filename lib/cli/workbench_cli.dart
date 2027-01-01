import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'agent_commands.dart';
import 'build_lock_commands.dart';
import '../build/build_requester.dart';
import 'daemon_launch_agent.dart';
import 'daemon_lifecycle.dart';
import 'deploy_commands.dart';
import 'finish_commands.dart';
import 'hand_over_commands.dart';
import '../journeys/journey_commands.dart';
import 'local_run_commands.dart';
import 'workbench_daemon_client.dart';
import 'workbench_package.dart';

/// The `workbench` command line: parses the first word and hands the rest to
/// the command group that owns it.
class WorkbenchCli({
  required final WorkbenchDaemonClient daemonClient,
  required final DeployCommands deployCommands,
  required final LocalRunCommands localRunCommands,
  required final BuildLockCommands buildLockCommands,
  required final AgentCommands agentCommands,
  required final FinishCommands finishCommands,
  required final HandOverCommands handOverCommands,
  required final DaemonLifecycle daemonLifecycle,
}) {
  static const usage = '''
Usage: workbench <command>

  health
  projects
  deploy <projectId> [projectId ...] [--ios|--macos] [--force] [--anyway] [--wait]
  job [jobId]
  wait <jobId> [jobId ...]
  history [projectId]
  cancel [jobId]
  runs
  builds
  agents [projectId] [--wait]
  plans [apply <event.json>]
  finish
  hand-over "<what changed>" <changed file>... [--app <project id>]...
  run <status|start|stop|reload|restart|rebuild|log> <projectId> [--macos|--meSim|--iphone]
  run info-logs <projectId> [--macos|--meSim|--iphone] on|off
  run eval <projectId> [--macos|--meSim|--iphone] '<dart expression>' [--library <uri suffix>]
  journeys list|run|replay [id ...]
  daemon start|stop|restart|status|install
''';

  /// Wires the commands to print on stdout.
  factory forThisCheckout() {
    final workbenchPackage = WorkbenchPackage.locate();
    final daemonClient = WorkbenchDaemonClient(
      workbenchPackage: workbenchPackage,
      httpClient: http.Client(),
      requestedBy: BuildRequester.forProcess(
        entryPoint: 'CLI',
        environment: Platform.environment,
      ),
      claudeSessionId: BuildRequester.sessionIdIn(Platform.environment),
    );
    return WorkbenchCli(
      daemonClient: daemonClient,
      deployCommands: DeployCommands(
        daemonClient: daemonClient,
        writeLine: stdout.writeln,
      ),
      localRunCommands: LocalRunCommands(
        daemonClient: daemonClient,
        writeLine: stdout.writeln,
      ),
      buildLockCommands: BuildLockCommands(
        daemonClient: daemonClient,
        writeLine: stdout.writeln,
      ),
      finishCommands: FinishCommands(
        workbenchPackage: workbenchPackage,
        writeLine: stdout.writeln,
        environment: Platform.environment,
        httpClient: http.Client(),
      ),
      handOverCommands: HandOverCommands(
        workbenchPackage: workbenchPackage,
        writeLine: stdout.writeln,
        environment: Platform.environment,
        httpClient: http.Client(),
      ),
      agentCommands: AgentCommands(
        daemonClient: daemonClient,
        writeLine: stdout.writeln,
        ownSessionId: BuildRequester.sessionIdIn(Platform.environment),
      ),
      daemonLifecycle: DaemonLifecycle(
        daemonClient: daemonClient,
        writeLine: stdout.writeln,
        launchAgent: DaemonLaunchAgent(
          workbenchPackage: workbenchPackage,
          homeDirectory: Platform.environment['HOME'] ?? '',
        ),
      ),
    );
  }

  Future<void> run(List<String> arguments) async {
    try {
      await _dispatch(arguments);
    } on CommandFailure catch (failure) {
      stderr.writeln(failure.message);
      exitCode = failure.exitCode;
    } finally {
      // Its idle connection would keep the process alive for another 15 s.
      daemonClient.httpClient.close();
    }
  }

  Future<void> _dispatch(List<String> arguments) async {
    final rest = arguments.skip(1).toList();
    switch (arguments.firstOrNull) {
      case 'health':
        await _health();
      case 'projects':
        await deployCommands.listProjects();
      case 'deploy':
        await deployCommands.deploy(rest);
      case 'job':
        await deployCommands.showJob(rest.firstOrNull);
      case 'wait':
        await deployCommands.wait(rest);
      case 'history':
        await deployCommands.showHistory(projectId: rest.firstOrNull);
      case 'cancel':
        await deployCommands.cancel(rest.firstOrNull);
      case 'runs':
        await localRunCommands.listRuns();
      case 'builds':
        await buildLockCommands.listBuildLocks();
      case 'agents':
        await agentCommands.run(rest);
      case 'finish':
        await finishCommands.finishShippedChanges();
      case 'hand-over':
        await handOverCommands.run(rest);
      case 'plans':
        await _plans(rest);
      case 'journeys':
        await JourneyCommands(WorkbenchPackage.locate().root.path).run(rest);
      case 'run':
        await localRunCommands.run(rest);
      case 'daemon':
        await daemonLifecycle.run(rest);
      case '-h' || '--help':
        stdout.write(usage);
      case null:
        throw CommandFailure(usage);
      case final unknown:
        throw CommandFailure('Unknown command: $unknown\n$usage');
    }
  }

  Future<void> _plans(List<String> arguments) async {
    switch (arguments) {
      case []:
        stdout.writeln((await daemonClient.get('/plans')).body);
      case ['apply', final filePath]:
        final Object? event;
        try {
          event = jsonDecode(await File(filePath).readAsString());
        } on FileSystemException catch (error) {
          throw CommandFailure('Could not read plan event: ${error.message}');
        } on FormatException catch (error) {
          throw CommandFailure('Invalid plan event JSON: ${error.message}');
        }
        if (event is! Map<String, dynamic>) {
          throw const CommandFailure('Expected a JSON plan event object.');
        }
        stdout.writeln(
          (await daemonClient.post('/plans/events', body: event)).body,
        );
      default:
        throw const CommandFailure(
          'Usage: workbench plans [apply <event.json>]',
        );
    }
  }

  Future<void> _health() async {
    if (await daemonClient.isHealthy) {
      stdout.writeln('ok ${daemonClient.baseUrl}');
      return;
    }
    throw const CommandFailure(WorkbenchDaemonClient.daemonDownHint);
  }
}
