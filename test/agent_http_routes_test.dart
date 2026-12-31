import 'dart:convert';
import 'dart:io';

import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:shelf/shelf.dart' as shelf;
import 'package:workbench/agents/agent_change_log.dart';
import 'package:workbench/agents/agents_at_work.dart';
import 'package:workbench/agents/change_hook_check.dart';
import 'package:workbench/agents/deploy_requests.dart';
import 'package:workbench/agents/open_agent_sessions.dart';
import 'package:workbench/server/deploy_server.dart';
import 'package:workbench/server/server_config.dart';

void main() {
  test('polls that arrive while the agents are being read share that '
      'reading', () async {
    dotenv.loadFromString(envString: 'SERVER_PASSWORD=test-password');
    final workspace = Directory.systemTemp.createTempSync('agent_routes_');
    addTearDown(() => workspace.deleteSync(recursive: true));
    final String claudeFolder = path.join(workspace.path, 'claude');
    File(path.join(claudeFolder, 'sessions', '1.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode({'pid': 1, 'sessionId': 'working'}));
    var readings = 0;
    final server = DeployServer(
      config: ServerConfig(
        port: 18794,
        flutterRoots: [path.join(workspace.path, 'Flutter')],
        deployRbPath: '',
      ),
      agentsAtWork: AgentsAtWork(
        openSessions: OpenAgentSessions(
          claudeFolder: claudeFolder,
          // Asked once by each reading.
          whichAreRunning: (processIds) async {
            readings++;
            await Future<void>.delayed(const Duration(milliseconds: 200));
            return processIds.toSet();
          },
        ),
        changeLog: AgentChangeLog(
          folder: path.join(claudeFolder, 'agent-work'),
        ),
        changeHookCheck: ChangeHookCheck(claudeFolder: claudeFolder),
        deployRequests: DeployRequests(),
      ),
    );
    addTearDown(server.dispose);
    final shelf.Handler service = server.buildHandler();
    Future<int> poll() async => (await service(
      shelf.Request(
        'GET',
        Uri.parse('http://mac.test/agents'),
        headers: {'Authorization': 'Bearer test-password'},
      ),
    )).statusCode;

    expect(await Future.wait([poll(), poll(), poll()]), [200, 200, 200]);
    expect(readings, 1);

    await poll();
    expect(readings, 2);
  });
}
