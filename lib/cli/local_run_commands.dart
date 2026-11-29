import 'dart:convert';

import 'package:http/http.dart' as http;

import 'workbench_daemon_client.dart';

/// The commands that act on one local run and answer with its new state.
/// The HTTP route is `/runs/<name>`.
enum LocalRunCommand() {
  start,
  stop,
  reload,
  restart,
  rebuild,
}

/// A parsed `workbench run <subcommand> [<projectId>] [flags]` line.
class LocalRunRequest({
  required final String subcommand,
  required final String? projectId,
  required final String deviceKey,

  /// The `on|off` of `info-logs`, or the Dart expression of `eval`.
  required final String? argument,
  required final String? librarySuffix,
}) {
  static const usage =
      'Usage: workbench run <status|start|stop|reload|restart|rebuild|log> '
      '<projectId> [--macos|--meSim|--iphone]\n'
      '       workbench run info-logs <projectId> [--macos|--meSim|--iphone] on|off\n'
      "       workbench run eval <projectId> [--macos|--meSim|--iphone] '<dart expression>' "
      '[--library <uri suffix>]';

  static final _subcommands = {
    'status',
    'log',
    'info-logs',
    'eval',
    ...{for (final command in LocalRunCommand.values) command.name},
  };

  /// [arguments] start at the subcommand. Throws [CliUsageException].
  factory parse(List<String> arguments) {
    final subcommand = arguments.firstOrNull;
    if (subcommand == null) throw CommandFailure(usage);
    if (!_subcommands.contains(subcommand)) {
      throw CommandFailure('Unknown run command: $subcommand\n$usage');
    }
    var deviceKey = 'macos';
    String? projectId;
    String? argument;
    String? librarySuffix;
    final rest = arguments.skip(1).toList();
    for (var index = 0; index < rest.length; index++) {
      switch (rest[index]) {
        case '--macos':
          deviceKey = 'macos';
        case '--meSim':
          deviceKey = 'meSim';
        case '--iphone':
          deviceKey = 'iphone';
        case '--library':
          if (++index >= rest.length) {
            throw CommandFailure('--library needs a library URI suffix');
          }
          librarySuffix = rest[index];
        case final flag when flag.startsWith('-'):
          throw CommandFailure('Unknown flag: $flag');
        case final positional:
          if (projectId == null) {
            projectId = positional;
          } else {
            argument ??= positional;
          }
      }
    }
    final needsProject = !(subcommand == 'status' && arguments.length == 1);
    if (needsProject && projectId == null) throw CommandFailure(usage);
    if (subcommand == 'info-logs' && argument != 'on' && argument != 'off') {
      throw CommandFailure(usage);
    }
    if (subcommand == 'eval' && argument == null) {
      throw CommandFailure(usage);
    }
    return LocalRunRequest(
      subcommand: subcommand,
      projectId: projectId,
      deviceKey: deviceKey,
      argument: argument,
      librarySuffix: librarySuffix,
    );
  }
}

/// `workbench runs` and `workbench run ...`: the daemon's local `flutter run`
/// sessions.
class LocalRunCommands({
  required final WorkbenchDaemonClient daemonClient,
  required final void Function(String line) writeLine,
}) {
  Future<void> listRuns() async {
    final response = await daemonClient.get('/runs');
    final runs = _runsIn(response);
    if (runs.isEmpty) {
      writeLine('no local runs');
      return;
    }
    runs.forEach(_printRun);
  }

  Future<void> run(List<String> arguments) async {
    final request = LocalRunRequest.parse(arguments);
    final projectId = request.projectId;
    if (projectId == null) return listRuns();
    final identity = {'projectId': projectId, 'deviceKey': request.deviceKey};
    switch (request.subcommand) {
      case 'status':
        await _showStatus(projectId, request.deviceKey);
      case 'log':
        await _showLog(identity);
      case 'info-logs':
        await _postForRun('/runs/info-logs', {
          ...identity,
          'enabled': request.argument == 'on',
        });
      case 'eval':
        await _evaluate({
          ...identity,
          'expression': request.argument,
          'librarySuffix': ?request.librarySuffix,
        });
      default:
        final command = LocalRunCommand.values.byName(request.subcommand);
        await _postForRun('/runs/${command.name}', identity);
    }
  }

  List<Map<String, dynamic>> _runsIn(http.Response response) {
    final payload = jsonDecode(response.body) as Map<String, dynamic>;
    return (payload['runs'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
  }

  Future<void> _showStatus(String projectId, String deviceKey) async {
    final response = await daemonClient.get('/runs');
    for (final run in _runsIn(response)) {
      if (run['projectId'] == projectId && run['deviceKey'] == deviceKey) {
        _printRun(run);
        return;
      }
    }
    writeLine('$projectId\t$deviceKey\tidle\tready=false');
  }

  Future<void> _showLog(Map<String, String> identity) async {
    final response = await daemonClient.get(
      '/runs/log?${Uri(queryParameters: identity).query}',
    );
    writeLine(response.body.trimRight());
  }

  Future<void> _postForRun(String route, Map<String, Object?> body) async {
    final response = await daemonClient.post(route, body: body);
    _printRun(jsonDecode(response.body) as Map<String, dynamic>);
  }

  Future<void> _evaluate(Map<String, Object?> body) async {
    final response = await daemonClient.post('/runs/eval', body: body);
    final payload = jsonDecode(response.body) as Map<String, dynamic>;
    writeLine('${payload['value']}');
  }

  void _printRun(Map<String, dynamic> run) {
    final errorMessage = run['errorMessage'] as String?;
    final details = [
      'ready=${run['readyForKeyCommands'] == true}',
      if (run['reattached'] == true) 'reattached=true',
      if (errorMessage != null && errorMessage.isNotEmpty)
        'error=$errorMessage',
    ];
    writeLine(
      '${run['projectId'] ?? '-'}\t${run['deviceKey'] ?? '-'}\t'
      '${run['status'] ?? 'idle'}\t${details.join(' ')}',
    );
  }
}
