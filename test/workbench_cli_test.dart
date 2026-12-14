import 'dart:convert';
import 'dart:io';

import 'package:workbench/cli/daemon_launch_agent.dart';
import 'package:workbench/cli/deploy_commands.dart';
import 'package:workbench/cli/local_run_commands.dart';
import 'package:workbench/cli/workbench_daemon_client.dart';
import 'package:workbench/cli/workbench_package.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final workbenchPackage = WorkbenchPackage(Directory('/checkout'));

  group('daemon launch agent', () {
    // Without this key launchd kills every local run when the daemon exits.
    test('lets local runs outlive the daemon', () {
      final plist = DaemonLaunchAgent(
        workbenchPackage: workbenchPackage,
        homeDirectory: '/home',
      ).plistContents;

      expect(plist, contains('<key>AbandonProcessGroup</key>\n  <true/>'));
      expect(plist, contains('<key>KeepAlive</key>\n  <true/>'));
    });
  });

  group('local run request', () {
    test('defaults to the macos device', () {
      final request = LocalRunRequest.parse(['reload', 'weather']);

      expect(request.projectId, 'weather');
      expect(request.deviceKey, 'macos');
    });

    test('reads device, expression and library flags in any order', () {
      final request = LocalRunRequest.parse([
        'eval',
        'weather',
        '--meSim',
        '1 + 1',
        '--library',
        'weather/main.dart',
      ]);

      expect(request.deviceKey, 'meSim');
      expect(request.argument, '1 + 1');
      expect(request.librarySuffix, 'weather/main.dart');
    });

    test('plain status lists every run', () {
      expect(LocalRunRequest.parse(['status']).projectId, isNull);
    });

    test('rejects what cannot be run', () {
      for (final arguments in [
        <String>[],
        ['bogus', 'weather'],
        ['reload'],
        ['reload', 'weather', '--nope'],
        ['info-logs', 'weather', 'maybe'],
        ['eval', 'weather'],
      ]) {
        expect(
          () => LocalRunRequest.parse(arguments),
          throwsA(isA<CommandFailure>()),
          reason: '$arguments',
        );
      }
    });
  });

  group('local run commands', () {
    test('each command posts to its own route for the chosen run', () async {
      final requests = <http.Request>[];
      final localRunCommands = LocalRunCommands(
        writeLine: (_) {},
        daemonClient: _daemonClient(workbenchPackage, (request) {
          requests.add(request);
          return http.Response(
            jsonEncode({'projectId': 'weather', 'status': 'running'}),
            200,
          );
        }),
      );

      for (final command in LocalRunCommand.values) {
        await localRunCommands.run([command.name, 'weather', '--meSim']);
      }

      expect(requests.map((request) => request.url.path), [
        for (final command in LocalRunCommand.values) '/runs/${command.name}',
      ]);
      expect(jsonDecode(requests.first.body), {
        'projectId': 'weather',
        'deviceKey': 'meSim',
      });
    });

    test('a failed command throws the daemon\'s error', () async {
      final localRunCommands = LocalRunCommands(
        writeLine: (_) {},
        daemonClient: _daemonClient(
          workbenchPackage,
          (_) => http.Response(jsonEncode({'error': 'no such run'}), 404),
        ),
      );

      expect(
        () => localRunCommands.run(['reload', 'weather']),
        throwsA(
          isA<CommandFailure>().having(
            (failure) => failure.message,
            'message',
            'no such run',
          ),
        ),
      );
    });
  });

  group('deploy', () {
    test('reads platform, force and wait flags among project ids', () {
      final request = DeployRequest.parse([
        'weather',
        '--macos',
        'books',
        '--force',
        '--wait',
      ]);

      expect(request.projectIds, ['weather', 'books']);
      expect(request.platform, 'macos');
      expect(request.force, isTrue);
      expect(request.wait, isTrue);
    });

    test('needs a project and rejects unknown flags', () {
      expect(
        () => DeployRequest.parse(['--force']),
        throwsA(isA<CommandFailure>()),
      );
      expect(
        () => DeployRequest.parse(['weather', '--nope']),
        throwsA(isA<CommandFailure>()),
      );
    });

    test('a project already in the queue is not an error', () async {
      final lines = <String>[];
      final deployCommands = DeployCommands(
        writeLine: lines.add,
        daemonClient: _daemonClient(
          workbenchPackage,
          (_) => http.Response(
            jsonEncode({
              'job': {
                'jobId': 'job-1',
                'projectId': 'weather',
                'status': 'queued',
              },
            }),
            409,
          ),
        ),
      );

      await deployCommands.deploy(['weather']);

      expect(lines.single, startsWith('job-1\tweather'));
    });

    test('cancel with no id stops the active deploy', () async {
      final requests = <String>[];
      final deployCommands = DeployCommands(
        writeLine: (_) {},
        daemonClient: _daemonClient(workbenchPackage, (request) {
          requests.add('${request.method} ${request.url.path}');
          return http.Response(jsonEncode({'ok': true}), 200);
        }),
      );

      await deployCommands.cancel(null);

      expect(requests, ['DELETE /jobs/active']);
    });

    test('named cancel sends only the identified job to the daemon', () async {
      final requests = <String>[];
      final lines = <String>[];
      final deployCommands = DeployCommands(
        writeLine: lines.add,
        daemonClient: _daemonClient(workbenchPackage, (request) {
          requests.add('${request.method} ${request.url.path}');
          if (request.url.path == '/jobs/done-1/cancel') {
            return http.Response(
              jsonEncode({'error': 'Job done-1 is not waiting or active'}),
              404,
            );
          }
          return http.Response(
            jsonEncode({
              'ok': true,
              'removedFromQueue': request.url.path == '/jobs/waiting-1/cancel',
            }),
            200,
          );
        }),
      );

      await deployCommands.cancel('waiting-1');
      await deployCommands.cancel('running-1');
      await expectLater(
        deployCommands.cancel('done-1'),
        throwsA(
          isA<CommandFailure>().having(
            (error) => error.message,
            'message',
            'Job done-1 is not waiting or active',
          ),
        ),
      );

      expect(requests, [
        'DELETE /jobs/waiting-1/cancel',
        'DELETE /jobs/running-1/cancel',
        'DELETE /jobs/done-1/cancel',
      ]);
      expect(lines, [
        'removed waiting-1 from the queue',
        'cancelled running-1',
      ]);
    });
  });
}

WorkbenchDaemonClient _daemonClient(
  WorkbenchPackage workbenchPackage,
  http.Response Function(http.Request request) respond,
) {
  return WorkbenchDaemonClient(
    workbenchPackage: workbenchPackage,
    httpClient: MockClient((request) async => respond(request)),
  );
}
