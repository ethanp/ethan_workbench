import 'dart:io';

import 'package:http/http.dart' as http;

import '../build/build_requester.dart';
import '../mcp/stdio_mcp_server.dart';
import 'agent_commands.dart';
import 'build_lock_commands.dart';
import 'daemon_launch_agent.dart';
import 'daemon_lifecycle.dart';
import 'deploy_commands.dart';
import 'local_run_commands.dart';
import 'workbench_daemon_client.dart';
import 'workbench_package.dart';

/// An MCP server (JSON-RPC over stdio) for the workbench daemon: the same
/// commands as the CLI, as typed tools.
class WorkbenchMcpServer(final WorkbenchDaemonClient daemonClient)
    extends StdioMcpServer {
  @override
  String get serverName => 'workbench';

  @override
  String get instructions =>
      'Runs, reloads and deploys the apps under Flutter/ through the '
      'Workbench daemon. Check run_status before starting or rebuilding. '
      'Deploy to the iPhone (platform ios, the default) only when the user '
      'asked for it.';
  static const _deviceProperty = {
    'type': 'string',
    'enum': ['macos', 'meSim', 'iphone'],
    'description': 'Local run device (default macos).',
  };
  static const _projectProperty = {
    'type': 'string',
    'description': 'Project id: its path under Flutter/ (see projects).',
  };

  factory forThisCheckout() {
    return WorkbenchMcpServer(
      WorkbenchDaemonClient(
        workbenchPackage: WorkbenchPackage.locate(),
        httpClient: http.Client(),
        requestedBy: BuildRequester.forProcess(
          entryPoint: 'MCP',
          environment: Platform.environment,
        ),
        claudeSessionId: BuildRequester.sessionIdIn(Platform.environment),
      ),
    );
  }

  @override
  late final List<McpTool> tools = [
    _tool('runs', 'List every local run and its status.', (
      arguments,
      writeLine,
    ) async {
      await _localRuns(writeLine).listRuns();
    }),
    _tool(
      'builds',
      'Who holds each build lock and who is waiting for it. A deploy or a '
          'local run build holds its project and platform\'s lock, so a start '
          'or deploy waits while another session builds the same project.',
      (arguments, writeLine) async {
        await BuildLockCommands(
          daemonClient: daemonClient,
          writeLine: writeLine,
        ).listBuildLocks();
      },
    ),
    _commandTool(
      name: 'agents',
      description:
          'Every open Claude Code session: whether it is working, waiting for '
          'an answer or finished, and the uncommitted files it changed. With '
          'project, only sessions that changed what a deploy of it builds: '
          'its folder and the shared packages it uses. To wait until '
          'the others finish, run `workbench agents <project> --wait` in the '
          'background instead.',
      properties: {'project': _projectProperty},
      required: [],
      isReadOnly: true,
      run: (arguments, writeLine) => AgentCommands(
        daemonClient: daemonClient,
        writeLine: writeLine,
        ownSessionId: BuildRequester.sessionIdIn(Platform.environment),
      ).list(projectId: arguments['project'] as String?),
    ),
    _runTool('run_status', 'Status of one local run (idle when none).', [
      'status',
    ], isReadOnly: true),
    _runTool('run_start', 'Start `flutter run` for a project on a device.', [
      'start',
    ]),
    _runTool('run_stop', 'Stop a local run.', ['stop']),
    _runTool(
      'run_reload',
      'Reload: hot reload changed Dart code. Use for widget, method body and '
          'style edits.',
      ['reload'],
    ),
    _runTool(
      'run_restart',
      'Restart: hot restart, resetting app state. Use for main(), initState, '
          'providers, global state, enums, schema.',
      ['restart'],
    ),
    _runTool(
      'run_rebuild',
      'Rebuild: stop and run `flutter run` again. Use for native code, '
          'pubspec, pods, .env, or when reload is unavailable.',
      ['rebuild'],
    ),
    _runTool('run_log', 'The local run\'s log (`flutter run` output).', [
      'log',
    ], isReadOnly: true),
    _commandTool(
      name: 'run_info_logs',
      description:
          'Turn streaming of the app\'s info-level ELogger lines into the run '
          'log on or off.',
      properties: {
        'project': _projectProperty,
        'device': _deviceProperty,
        'enabled': {'type': 'boolean'},
      },
      required: ['project', 'enabled'],
      run: (arguments, writeLine) => _localRuns(writeLine).run([
        'info-logs',
        arguments['project'] as String,
        ..._deviceFlag(arguments),
        arguments['enabled'] == true ? 'on' : 'off',
      ]),
    ),
    _commandTool(
      name: 'run_eval',
      description:
          'Evaluate a Dart expression in a running app and return its '
          'toString(). Read live state or the in-memory log buffer.',
      properties: {
        'project': _projectProperty,
        'device': _deviceProperty,
        'expression': {'type': 'string'},
        'library': {
          'type': 'string',
          'description':
              'Library URI suffix to evaluate in, such as '
              'finances/main.dart.',
        },
      },
      required: ['project', 'expression'],
      run: (arguments, writeLine) => _localRuns(writeLine).run([
        'eval',
        arguments['project'] as String,
        ..._deviceFlag(arguments),
        arguments['expression'] as String,
        if (arguments['library'] != null) ...[
          '--library',
          arguments['library'] as String,
        ],
      ]),
    ),
    _tool('projects', 'List deployable projects: id, name, platforms.', (
      arguments,
      writeLine,
    ) async {
      await _deployCommands(writeLine).listProjects();
    }),
    _commandTool(
      name: 'deploy',
      description:
          'Queue deploys, one per project. Returns immediately unless wait is '
          'set; then it returns once every one has finished, and is an error '
          'if any failed or was cancelled. A deploy is held while another '
          'session has unfinished changes in what it builds, then begins by '
          'itself; the answer names whom it waits for.',
      properties: {
        'projects': {
          'type': 'array',
          'items': {'type': 'string'},
        },
        'platform': {
          'type': 'string',
          'enum': ['ios', 'macos'],
          'description': 'Default ios (the phone).',
        },
        'force': {
          'type': 'boolean',
          'description': 'Deploy even when nothing changed.',
        },
        'wait': {
          'type': 'boolean',
          'description': 'Return only when the deploys have finished.',
        },
        'anyway': {
          'type': 'boolean',
          'description':
              'Do not hold it for other sessions. Only when the user said to '
              'deploy without waiting for them.',
        },
      },
      required: ['projects'],
      run: (arguments, writeLine) => _deployCommands(writeLine).deploy([
        ...(arguments['projects'] as List<dynamic>).cast<String>(),
        '--${arguments['platform'] ?? 'ios'}',
        if (arguments['force'] == true) '--force',
        if (arguments['wait'] == true) '--wait',
        if (arguments['anyway'] == true) '--anyway',
      ]),
    ),
    _commandTool(
      name: 'job',
      description:
          'Status of a deploy job; the active job when jobId is omitted.',
      properties: {
        'jobId': {'type': 'string'},
      },
      required: [],
      isReadOnly: true,
      run: (arguments, writeLine) =>
          _deployCommands(writeLine).showJob(arguments['jobId'] as String?),
    ),
    _commandTool(
      name: 'deploy_history',
      description:
          'Deploys that ran, newest first, with how each ended. Jobs removed '
          'from the queue before they started are not listed.',
      properties: {
        'project': _projectProperty,
        'limit': {'type': 'integer', 'description': 'Default 10.'},
      },
      required: [],
      isReadOnly: true,
      run: (arguments, writeLine) => _deployCommands(writeLine).showHistory(
        projectId: arguments['project'] as String?,
        limit: arguments['limit'] as int? ?? 10,
      ),
    ),
    _commandTool(
      name: 'deploy_cancel',
      description:
          'Stop the active deploy, or remove a waiting job from the queue '
          'when jobId is given. The next waiting deploy still starts.',
      properties: {
        'jobId': {'type': 'string'},
      },
      required: [],
      run: (arguments, writeLine) =>
          _deployCommands(writeLine).cancel(arguments['jobId'] as String?),
    ),
    _tool('daemon_status', 'Whether the workbench daemon is running.', (
      arguments,
      writeLine,
    ) async {
      await _daemonLifecycle(writeLine).status();
    }),
  ];

  /// A tool that shows the model what a command of the CLI writes, and is an
  /// error when the command fails.
  McpTool _commandTool({
    required String name,
    required String description,
    required Map<String, Object?> properties,
    required List<String> required,
    bool isReadOnly = false,
    required Future<void> Function(
      Map<String, dynamic> arguments,
      void Function(String line) writeLine,
    )
    run,
  }) => McpTool(
    name: name,
    description: description,
    properties: properties,
    required: required,
    isReadOnly: isReadOnly,
    run: (arguments) async {
      final output = <String>[];
      var failed = false;
      try {
        await run(arguments, output.add);
      } on CommandFailure catch (failure) {
        failed = true;
        output.add(failure.message);
      } catch (problem) {
        failed = true;
        output.add('$problem');
      }
      return McpToolResult.text(output.join('\n'), isError: failed);
    },
  );

  /// A read-only tool that takes no arguments.
  McpTool _tool(
    String name,
    String description,
    Future<void> Function(
      Map<String, dynamic> arguments,
      void Function(String line) writeLine,
    )
    run,
  ) {
    return _commandTool(
      name: name,
      description: description,
      properties: {},
      required: [],
      isReadOnly: true,
      run: run,
    );
  }

  /// A tool that runs `workbench run <subcommand> <project> [device]`.
  McpTool _runTool(
    String name,
    String description,
    List<String> subcommand, {
    bool isReadOnly = false,
  }) {
    return _commandTool(
      name: name,
      description: description,
      properties: {'project': _projectProperty, 'device': _deviceProperty},
      required: ['project'],
      isReadOnly: isReadOnly,
      run: (arguments, writeLine) => _localRuns(writeLine).run([
        ...subcommand,
        arguments['project'] as String,
        ..._deviceFlag(arguments),
      ]),
    );
  }

  List<String> _deviceFlag(Map<String, dynamic> arguments) {
    final device = arguments['device'] as String?;
    return device == null ? const [] : ['--$device'];
  }

  LocalRunCommands _localRuns(void Function(String line) writeLine) =>
      LocalRunCommands(daemonClient: daemonClient, writeLine: writeLine);

  DeployCommands _deployCommands(void Function(String line) writeLine) =>
      DeployCommands(daemonClient: daemonClient, writeLine: writeLine);

  DaemonLifecycle _daemonLifecycle(void Function(String line) writeLine) =>
      DaemonLifecycle(
        daemonClient: daemonClient,
        writeLine: writeLine,
        launchAgent: DaemonLaunchAgent(
          workbenchPackage: daemonClient.workbenchPackage,
          homeDirectory: Platform.environment['HOME'] ?? '',
        ),
      );
}
