import 'dart:convert';
import 'dart:io';

import 'package:ethan_workbench/cli/workbench_daemon_client.dart';
import 'package:ethan_workbench/cli/workbench_mcp_server.dart';
import 'package:ethan_workbench/cli/workbench_package.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final requests = <http.Request>[];
  late http.Response Function(http.Request request) respond;
  late WorkbenchMcpServer server;

  setUp(() {
    requests.clear();
    respond = (_) => http.Response(
      jsonEncode({'projectId': 'weather', 'status': 'running'}),
      200,
    );
    server = WorkbenchMcpServer(
      WorkbenchDaemonClient(
        workbenchPackage: WorkbenchPackage(Directory('/checkout')),
        httpClient: MockClient((request) async {
          requests.add(request);
          return respond(request);
        }),
      ),
    );
  });

  Future<Map<String, dynamic>> call(
    String tool,
    Map<String, Object?> arguments,
  ) async {
    final reply = await server.handle({
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'tools/call',
      'params': {'name': tool, 'arguments': arguments},
    });
    return reply!['result'] as Map<String, dynamic>;
  }

  test('offers reload, restart and rebuild as tools', () async {
    final reply = await server.handle({
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'tools/list',
    });

    final toolNames = (reply!['result']['tools'] as List<dynamic>).map(
      (tool) => tool['name'],
    );
    expect(
      toolNames,
      containsAll(['run_reload', 'run_restart', 'run_rebuild', 'deploy']),
    );
  });

  test('a run tool acts on the chosen project and device', () async {
    final toolReply = await call('run_reload', {
      'project': 'weather',
      'device': 'meSim',
    });

    expect(requests.single.url.path, '/runs/reload');
    expect(jsonDecode(requests.single.body), {
      'projectId': 'weather',
      'deviceKey': 'meSim',
    });
    expect(toolReply['isError'], isFalse);
    expect(toolReply['content'][0]['text'], contains('running'));
  });

  test('a daemon error comes back as a tool error', () async {
    respond = (_) => http.Response(jsonEncode({'error': 'no such run'}), 404);

    final toolReply = await call('run_reload', {'project': 'weather'});

    expect(toolReply['isError'], isTrue);
    expect(toolReply['content'][0]['text'], 'no such run');
  });

  test('notifications get no reply', () async {
    expect(
      await server.handle({
        'jsonrpc': '2.0',
        'method': 'notifications/initialized',
      }),
      isNull,
    );
  });
}
