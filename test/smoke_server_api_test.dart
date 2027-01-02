import 'dart:convert';
import 'dart:io';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/server/deploy_server.dart';
import 'package:workbench/server/server_config.dart';
import 'package:workbench/sync/powersync_schema.dart';
import 'package:shelf/shelf.dart';

import 'support/sessions_noted_in_folder.dart';

void main() {
  test('deploy server API requires shared password for projects', () async {
    final fixtureRoot = Directory.systemTemp.createTempSync('workbench_smoke_');
    addTearDown(() => fixtureRoot.deleteSync(recursive: true));

    final sampleAppDirectory = Directory(
      path.join(fixtureRoot.path, 'sample_app'),
    )..createSync();
    File(path.join(sampleAppDirectory.path, 'pubspec.yaml'))
        .writeAsStringSync('name: sample_app\n');
    Directory(path.join(sampleAppDirectory.path, 'ios')).createSync();

    final deployRbPath = path.join(fixtureRoot.path, 'deploy.rb');
    File(deployRbPath).writeAsStringSync("# fixture\n");

    dotenv.loadFromString(
      envString:
          '''
SERVER_PORT=18787
SERVER_PASSWORD=test-password
FLUTTER_ROOT=${fixtureRoot.path}
DEPLOY_RB=$deployRbPath
''',
    );

    final config = ServerConfig(
      port: 18787,
      flutterRoots: [fixtureRoot.path],
      deployRbPath: deployRbPath,
    );

    final server = DeployServer(
      config: config,
      agentsAtWork: sessionsNotedIn(path.join(fixtureRoot.path, 'claude')),
    );
    addTearDown(server.dispose);
    final handler = server.buildHandler();

    final health = await handler(
      Request('GET', Uri.parse('http://localhost/health')),
    );
    expect(health.statusCode, 200);

    final unauthorized = await handler(
      Request('GET', Uri.parse('http://localhost/projects')),
    );
    expect(unauthorized.statusCode, 401);

    final wrongPassword = await handler(
      Request(
        'GET',
        Uri.parse('http://localhost/projects'),
        headers: {'Authorization': 'Bearer wrong'},
      ),
    );
    expect(wrongPassword.statusCode, 401);

    final projectsResponse = await handler(
      Request(
        'GET',
        Uri.parse('http://localhost/projects'),
        headers: {'Authorization': 'Bearer test-password'},
      ),
    );
    expect(projectsResponse.statusCode, 200);
    final payload = jsonDecode(
      await projectsResponse.readAsString(),
    ) as Map<String, dynamic>;
    final projects = payload['projects'] as List<dynamic>;
    expect(
      projects.any((project) => project['projectId'] == 'sample_app'),
      isTrue,
    );

    Future<int> historyStatusFor(String startedBefore) async {
      final response = await handler(
        Request(
          'GET',
          Uri.parse('http://localhost/jobs/history')
              .replace(queryParameters: {'startedBefore': startedBefore}),
          headers: {'Authorization': 'Bearer test-password'},
        ),
      );
      return response.statusCode;
    }

    expect(await historyStatusFor('1766600000000'), 200);
    expect(await historyStatusFor('yesterday'), 400);

    // The fixture root has no sync apps.
    final backupsResponse = await handler(
      Request(
        'GET',
        Uri.parse('http://localhost/backups'),
        headers: {'Authorization': 'Bearer test-password'},
      ),
    );
    expect(backupsResponse.statusCode, 200);
    expect(
      (jsonDecode(await backupsResponse.readAsString()) as Map)['apps'],
      isEmpty,
    );

    Future<Response> refreshProjects() async => handler(
      Request(
        'POST',
        Uri.parse('http://localhost/status/refresh'),
        headers: {'Authorization': 'Bearer test-password'},
        body: jsonEncode({
          'kinds': ['projects'],
        }),
      ),
    );
    expect((await refreshProjects()).statusCode, 503);

    final database = await RealDataSnapshot(fixtureRoot)
        .openWith(workbenchSchema);
    addTearDown(database.close);
    server.publishStatusThrough(database);
    final Response refreshed = await refreshProjects();
    expect(jsonDecode(await refreshed.readAsString()), {'failed': <String>[]});
    final statusRow = await database.get(
      "SELECT report FROM mac_status WHERE id = 'projects'",
    );
    final published = jsonDecode(statusRow['report'] as String) as Map;
    final publishedProject = (published['projects'] as List).single as Map;
    // What `/projects` leaves out until the changes are looked for.
    expect(publishedProject.remove('sourceStatus'), {'ios': 'neverDeployed'});
    expect(
      publishedProject,
      ((payload as Map)['projects'] as List).single as Map
        ..remove('sourceStatus'),
    );
  });

  test('deploy server fails closed when SERVER_PASSWORD is empty', () async {
    final fixtureRoot = Directory.systemTemp.createTempSync(
      'workbench_smoke_empty_pw_',
    );
    addTearDown(() => fixtureRoot.deleteSync(recursive: true));
    final deployRbPath = path.join(fixtureRoot.path, 'deploy.rb');
    File(deployRbPath).writeAsStringSync("# fixture\n");

    dotenv.loadFromString(
      envString:
          '''
SERVER_PORT=18788
SERVER_PASSWORD=
FLUTTER_ROOT=${fixtureRoot.path}
DEPLOY_RB=$deployRbPath
''',
    );

    final server = DeployServer(
      agentsAtWork: sessionsNotedIn(path.join(fixtureRoot.path, 'claude')),
      config: ServerConfig(
        port: 18788,
        flutterRoots: [fixtureRoot.path],
        deployRbPath: deployRbPath,
      ),
    );
    addTearDown(server.dispose);
    final handler = server.buildHandler();

    final response = await handler(
      Request(
        'GET',
        Uri.parse('http://localhost/projects'),
        headers: {'Authorization': 'Bearer anything'},
      ),
    );
    expect(response.statusCode, 401);
    final body =
        jsonDecode(await response.readAsString()) as Map<String, dynamic>;
    expect(body['error'], contains('SERVER_PASSWORD'));
  });

  test(
    'the port takes connections from this Mac and from nowhere else',
    () async {
      dotenv.loadFromString(envString: 'SERVER_PASSWORD=test-password');
      final fixtureRoot = Directory.systemTemp.createTempSync(
        'workbench_loopback_',
      );
      addTearDown(() => fixtureRoot.deleteSync(recursive: true));
      final server = DeployServer(
        agentsAtWork: sessionsNotedIn(path.join(fixtureRoot.path, 'claude')),
        config: ServerConfig(
          port: 0,
          flutterRoots: [fixtureRoot.path],
          deployRbPath: path.join(fixtureRoot.path, 'deploy.rb'),
        ),
      );
      addTearDown(server.dispose);
      await server.start();
      final int port = server.boundPort!;

      final onLoopback = await Socket.connect(
        InternetAddress.loopbackIPv4,
        port,
      );
      onLoopback.destroy();

      // Another machine connects to one of these.
      final List<InternetAddress> networkAddresses = [
        for (final interface in await NetworkInterface.list(
          type: InternetAddressType.IPv4,
        ))
          ...interface.addresses,
      ];
      for (final address in networkAddresses) {
        await expectLater(
          Socket.connect(address, port, timeout: const Duration(seconds: 2)),
          throwsA(isA<SocketException>()),
          reason: 'the port must not be open on a network address',
        );
      }
    },
  );
}
