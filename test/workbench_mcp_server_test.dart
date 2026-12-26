import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:workbench/cli/workbench_daemon_client.dart';
import 'package:workbench/cli/workbench_mcp_server.dart';
import 'package:workbench/cli/workbench_package.dart';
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

  test('a bad line or bad arguments do not end the server', () async {
    final replies = <Map<String, dynamic>>[];
    await server.serve(
      Stream.fromIterable([
        'not json',
        '[]',
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'tools/call',
          'params': {'name': 'run_status', 'arguments': <String, Object?>{}},
        }),
        jsonEncode({'jsonrpc': '2.0', 'id': 2, 'method': 'ping'}),
      ]),
      (reply) => replies.add(jsonDecode(reply) as Map<String, dynamic>),
    );

    Map<String, dynamic> replyTo(int id) =>
        replies.singleWhere((reply) => reply['id'] == id);
    expect(
      replies
          .where((reply) => reply['id'] == null)
          .map((reply) => reply['error']['code']),
      [-32700, -32600],
    );
    expect(replyTo(1)['result']['isError'], isTrue);
    expect(replyTo(2)['result'], isEmpty);
  });

  test('a daemon error comes back as a tool error', () async {
    respond = (_) => http.Response(jsonEncode({'error': 'no such run'}), 404);

    final toolReply = await call('run_reload', {'project': 'weather'});

    expect(toolReply['isError'], isTrue);
    expect(toolReply['content'][0]['text'], 'no such run');
  });

  test(
    'a waiting deploy answers once done, without holding up others',
    () async {
      final finished = Completer<void>();
      server = WorkbenchMcpServer(
        WorkbenchDaemonClient(
          workbenchPackage: WorkbenchPackage(Directory('/checkout')),
          httpClient: MockClient((request) async {
            if (request.method == 'GET') await finished.future;
            return http.Response(
              jsonEncode({'jobId': 'job-1', 'status': 'succeeded'}),
              200,
            );
          }),
        ),
      );
      final lines = StreamController<String>();
      final replies = <Map<String, dynamic>>[];
      final served = server.serve(
        lines.stream,
        (reply) => replies.add(jsonDecode(reply) as Map<String, dynamic>),
      );

      lines.add(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'tools/call',
          'params': {
            'name': 'deploy',
            'arguments': {
              'projects': ['weather'],
              'wait': true,
            },
          },
        }),
      );
      lines.add(jsonEncode({'jsonrpc': '2.0', 'id': 2, 'method': 'ping'}));
      await pumpEventQueue();
      expect(replies.map((reply) => reply['id']), [2]);

      finished.complete();
      await lines.close();
      await served;
      expect(replies.last['id'], 1);
      expect(
        replies.last['result']['content'][0]['text'],
        contains('succeeded'),
      );
    },
  );

  test('deploy history lists how each deploy of a project ended', () async {
    Map<String, Object?> run(String projectId, {required bool cancelled}) => {
      'runId': 'run-$projectId',
      'projectId': projectId,
      'projectName': projectId,
      'platform': 'ios',
      'status': 'failed',
      'startedAt': '2026-12-24T15:00:56.000',
      'finishedAt': '2026-12-24T15:09:16.000',
      'outcome': cancelled ? 'Cancelled' : 'Failed',
    };
    respond = (_) => http.Response(
      jsonEncode({
        'runs': [
          run('books', cancelled: true),
          run('weather', cancelled: false),
        ],
      }),
      200,
    );

    final toolReply = await call('deploy_history', {'project': 'books'});

    expect(requests.single.url.path, '/jobs/history');
    final String listed = toolReply['content'][0]['text'] as String;
    expect(listed, contains('Cancelled'));
    expect(listed, contains('took 500s'));
    expect(listed, isNot(contains('weather')));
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
