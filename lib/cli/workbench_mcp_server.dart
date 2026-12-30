import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../build/build_requester.dart';
import 'agent_commands.dart';
import 'build_lock_commands.dart';
import 'daemon_launch_agent.dart';
import 'daemon_lifecycle.dart';
import 'deploy_commands.dart';
import 'local_run_commands.dart';
import 'workbench_daemon_client.dart';
import 'workbench_package.dart';

/// One tool the server offers; [run] returns the text shown to the model and
/// throws [CommandFailure] to report an error.
class McpTool({
  required final String name,
  required final String description,
  required final Map<String, Object?> properties,
  required final List<String> required,

  /// Changes nothing, so a client may call it without asking the user.
  final bool isReadOnly = false,
  required final Future<void> Function(
    Map<String, dynamic> arguments,
    void Function(String line) writeLine,
  )
  run,
}) {
  Map<String, Object?> get descriptor => {
    'name': name,
    'description': description,
    'inputSchema': {
      'type': 'object',
      'properties': properties,
      'required': required,
      'additionalProperties': false,
    },
    'annotations': {'readOnlyHint': isReadOnly},
  };
}

/// An MCP server (JSON-RPC over stdio) for the workbench daemon: the same
/// commands as the CLI, as typed tools.
class WorkbenchMcpServer(final WorkbenchDaemonClient daemonClient) {
  /// Newest first; the same list as ethan_sync's stdio_mcp.mjs.
  static const _protocolVersions = [
    '2025-11-25',
    '2025-06-18',
    '2025-03-26',
    '2024-11-05',
  ];
  static const _instructions =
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
    McpTool(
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
    McpTool(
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
    McpTool(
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
    McpTool(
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
    McpTool(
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
    McpTool(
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
    McpTool(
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
    return McpTool(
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
    return McpTool(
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

  /// Serves newline-delimited JSON-RPC from stdin until it closes.
  Future<void> serveStdio() => serve(
    stdin.transform(utf8.decoder).transform(const LineSplitter()),
    stdout.writeln,
  );

  /// Answers each request of [lines] as it finishes, not in the order asked, so
  /// a tool that waits (a deploy) does not hold up the others.
  Future<void> serve(
    Stream<String> lines,
    void Function(String reply) writeReply,
  ) async {
    final answering = <Future<void>>[];
    await for (final line in lines) {
      if (line.trim().isEmpty) continue;
      final Object? message;
      try {
        message = jsonDecode(line);
      } on FormatException {
        writeReply(jsonEncode(_error(null, -32700, 'Parse error')));
        continue;
      }
      if (message is! Map<String, dynamic>) {
        writeReply(jsonEncode(_error(null, -32600, 'Invalid request')));
        continue;
      }
      answering.add(
        handle(message).then((reply) {
          if (reply != null) writeReply(jsonEncode(reply));
        }),
      );
    }
    await Future.wait(answering);
  }

  /// The JSON-RPC reply to [message], or null for a notification.
  Future<Map<String, dynamic>?> handle(Map<String, dynamic> message) async {
    final id = message['id'];
    if (id == null) return null;
    try {
      return {'jsonrpc': '2.0', 'id': id, 'result': await _resultFor(message)};
    } on FormatException catch (problem) {
      return _error(id, -32601, problem.message);
    }
  }

  Future<Map<String, Object?>> _resultFor(Map<String, dynamic> message) async {
    final params = message['params'] as Map<String, dynamic>? ?? const {};
    switch (message['method']) {
      case 'initialize':
        return {
          'protocolVersion':
              _protocolVersions.contains(params['protocolVersion'])
              ? params['protocolVersion']
              : _protocolVersions.first,
          'capabilities': {'tools': <String, Object?>{}},
          'serverInfo': {'name': 'workbench', 'version': '1.0.0'},
          'instructions': _instructions,
        };
      case 'ping':
        return {};
      case 'tools/list':
        return {'tools': tools.map((tool) => tool.descriptor).toList()};
      case 'tools/call':
        return _callTool(
          params['name'] as String,
          params['arguments'] as Map<String, dynamic>? ?? const {},
        );
    }
    throw FormatException('Unknown method: ${message['method']}');
  }

  Future<Map<String, Object?>> _callTool(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final tool = tools.where((candidate) => candidate.name == name).firstOrNull;
    if (tool == null) throw FormatException('Unknown tool: $name');
    final output = <String>[];
    var failed = false;
    try {
      await tool.run(arguments, output.add);
    } on CommandFailure catch (failure) {
      failed = true;
      output.add(failure.message);
    } catch (problem) {
      // Uncaught, it would end the server and every call it is answering.
      failed = true;
      output.add('$problem');
    }
    return {
      'content': [
        {'type': 'text', 'text': output.join('\n')},
      ],
      'isError': failed,
    };
  }

  Map<String, dynamic> _error(Object? id, int code, String message) => {
    'jsonrpc': '2.0',
    'id': id,
    'error': {'code': code, 'message': message},
  };
}
