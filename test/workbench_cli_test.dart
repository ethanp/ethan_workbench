import 'dart:convert';
import 'dart:io';

import 'package:workbench/cli/build_lock_commands.dart';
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

    // Without staging, two iPhone deploys never overlap.
    test('has the daemon build two apps at once, installing from copies', () {
      final plist = DaemonLaunchAgent(
        workbenchPackage: workbenchPackage,
        homeDirectory: '/home',
      ).plistContents;

      expect(
        plist,
        contains('<key>WORKBENCH_STAGED_DEPLOYS</key>\n    <string>1</string>'),
      );
      expect(
        plist,
        contains('<key>WORKBENCH_DEPLOY_WORKERS</key>\n    <string>2</string>'),
      );
    });

    test('runs the script that compiles the daemon and becomes it', () {
      final plist = DaemonLaunchAgent(
        workbenchPackage: workbenchPackage,
        homeDirectory: '/home',
      ).plistContents;

      expect(
        plist,
        contains('<string>/checkout/scripts/workbench-daemon</string>'),
      );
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

    test('a refused deploy says why', () async {
      final deployCommands = DeployCommands(
        writeLine: (_) {},
        daemonClient: _daemonClient(
          workbenchPackage,
          (request) =>
              http.Response(jsonEncode({'error': 'Factory paused'}), 409),
        ),
      );

      await expectLater(
        deployCommands.deploy(['books']),
        throwsA(
          isA<CommandFailure>().having(
            (failure) => failure.message,
            'message',
            'Factory paused',
          ),
        ),
      );
    });

    test('wait ends once every job has, and gives up at its limit', () async {
      final lines = <String>[];
      DeployCommands waiting(String status, {required Duration waitLimit}) =>
          DeployCommands(
            writeLine: lines.add,
            waitLimit: waitLimit,
            daemonClient: _daemonClient(
              workbenchPackage,
              (request) => http.Response(
                jsonEncode({'jobId': 'j1', 'status': status}),
                200,
              ),
            ),
          );

      await waiting(
        'succeeded',
        waitLimit: const Duration(minutes: 1),
      ).wait(['j1', 'j2']);
      expect(lines, ['j1\tsucceeded', 'j2\tsucceeded']);

      await expectLater(
        waiting('running', waitLimit: Duration.zero).wait(['j1']),
        throwsA(
          isA<CommandFailure>().having(
            (failure) => failure.exitCode,
            'exit code',
            124,
          ),
        ),
      );
    });

    test(
      'wait sits out a daemon restart, but not a daemon that stays away',
      () async {
        final lines = <String>[];
        var polls = 0;
        DeployCommands waiting({
          required int pollsAway,
          Duration restartLimit = const Duration(minutes: 1),
        }) => DeployCommands(
          writeLine: lines.add,
          daemonClient: WorkbenchDaemonClient(
            workbenchPackage: workbenchPackage,
            restartLimit: restartLimit,
            httpClient: MockClient((request) async {
              if (polls++ < pollsAway) throw http.ClientException('refused');
              if (polls == pollsAway + 1 && pollsAway > 1) {
                return http.Response(jsonEncode({'error': 'starting'}), 503);
              }
              return http.Response(
                jsonEncode({'jobId': 'j1', 'status': 'succeeded'}),
                200,
              );
            }),
          ),
        );

        await waiting(pollsAway: 1).wait(['j1']);
        expect(lines.last, 'j1\tsucceeded');

        // Back, but not yet ready to say what its jobs are.
        polls = 0;
        await waiting(pollsAway: 2).wait(['j1']);
        expect(lines.last, 'j1\tsucceeded');

        polls = 0;
        await expectLater(
          waiting(pollsAway: 1, restartLimit: Duration.zero).wait(['j1']),
          throwsA(
            isA<CommandFailure>().having(
              (failure) => failure.message,
              'message',
              WorkbenchDaemonClient.daemonDownHint,
            ),
          ),
        );
      },
    );

    test('says whom a held deploy waits for, once', () async {
      final lines = <String>[];
      var polls = 0;
      Map<String, Object?> job(String status, {bool held = false}) => {
        'jobId': 'j1',
        'projectId': 'books',
        'platform': 'macos',
        'status': status,
        if (held)
          'hold': {
            'projectName': null,
            'blockers': [
              {'name': 'Add shelves', 'state': 'working'},
            ],
          },
      };
      final deployCommands = DeployCommands(
        daemonClient: WorkbenchDaemonClient(
          workbenchPackage: WorkbenchPackage(Directory('/checkout')),
          httpClient: MockClient((request) async {
            if (request.method == 'POST') {
              expect((jsonDecode(request.body) as Map)['anyway'], isFalse);
              return http.Response(jsonEncode(job('waiting')), 200);
            }
            polls++;
            return http.Response(
              jsonEncode(
                polls < 2 ? job('waiting', held: true) : job('succeeded'),
              ),
              200,
            );
          }),
        ),
        writeLine: lines.add,
      );
      await deployCommands.deploy(['books', '--macos', '--wait']);
      expect(lines, [
        'j1\tbooks\tmacos\twaiting',
        'j1\twaiting',
        '  held: Waits for “Add shelves”. It deploys by itself after that.',
        'j1\tsucceeded',
      ]);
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

  group('builds', () {
    test('names the holder and each waiter', () async {
      final lines = <String>[];
      final now = DateTime.now();
      final buildLockCommands = BuildLockCommands(
        writeLine: lines.add,
        daemonClient: _daemonClient(
          workbenchPackage,
          (_) => http.Response(
            jsonEncode({
              'buildLocks': [
                {
                  'label': 'workouts macOS',
                  'holder': {
                    'description': 'deploy for Claude session local_aaa (MCP)',
                    'heldSince': now
                        .subtract(const Duration(seconds: 75))
                        .toIso8601String(),
                  },
                  'waiting': [
                    {
                      'description': 'local run for Workbench app',
                      'requestedAt': now
                          .subtract(const Duration(seconds: 5))
                          .toIso8601String(),
                    },
                  ],
                },
              ],
            }),
            200,
          ),
        ),
      );

      await buildLockCommands.listBuildLocks();

      expect(lines, [
        'workouts macOS: held by deploy for Claude session local_aaa (MCP) '
            'for 1:15',
        '  waiting: local run for Workbench app for 0:05',
      ]);
    });

    test('says when no build lock is held', () async {
      final lines = <String>[];
      await BuildLockCommands(
        writeLine: lines.add,
        daemonClient: _daemonClient(
          workbenchPackage,
          (_) => http.Response(jsonEncode({'buildLocks': []}), 200),
        ),
      ).listBuildLocks();

      expect(lines, ['no build locks held']);
    });

    test('every request names who is asking', () async {
      String? requester;
      final daemonClient = WorkbenchDaemonClient(
        workbenchPackage: workbenchPackage,
        requestedBy: 'Claude session local_aaa (CLI)',
        httpClient: MockClient((request) async {
          requester = request.headers['X-Workbench-Requester'];
          return http.Response(jsonEncode({'runs': []}), 200);
        }),
      );

      await daemonClient.get('/runs');

      expect(requester, 'Claude session local_aaa (CLI)');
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
