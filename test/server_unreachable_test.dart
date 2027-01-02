import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/agents/agent_work.dart';
import 'package:workbench/backups/backup_report.dart';
import 'package:workbench/build/build_requester.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy_queue.dart';
import 'package:workbench/deploy/job_screen.dart';
import 'package:workbench/line_age/line_age_analysis.dart';
import 'package:workbench/line_age/line_age_report.dart';
import 'package:workbench/line_age/line_age_screen.dart';
import 'package:workbench/phone/deploy_http_client.dart';
import 'package:workbench/phone/mac_notice_strip.dart';
import 'package:workbench/phone/route_to_daemon.dart';
import 'package:workbench/phone/server_request_exception.dart';
import 'package:workbench/phone/phone_home.dart';
import 'package:workbench/phone/phone_session.dart';
import 'package:workbench/projects/projects_screen.dart';

import 'support/feedback_service_sample.dart';
import 'support/projects_screen_sample.dart';
import 'support/route_through_home_server_sample.dart';

const String _connectionRefused =
    'ClientException with SocketException: Connection refused '
    '(OS Error: Connection refused, errno = 61), '
    'uri=http://127.0.0.1:8787/projects';

/// The Mac's own app, whose requests get [network]'s answers.
DeployServerClient _macApp(MockClientHandler network) => DeployServerClient(
  requestedBy: BuildRequester.workbenchApp,
  route: RouteOnThisMac(baseUrl: 'http://127.0.0.1:8787', password: 'pw'),
  httpClient: MockClient(network),
);

/// What the phone gets while each part is missing, as the relay says it.
http.Response _relayRefusal(String reason, {int status = 503}) => http.Response(
  jsonEncode({
    'error': reason,
    'reason': reason,
    'lastSeenAt': clock
        .now()
        .subtract(const Duration(minutes: 20))
        .toUtc()
        .toIso8601String(),
  }),
  status,
);

Never _homeServerNotReached() =>
    throw http.ClientException('HTTP connection timed out');

DeployJob _deployJob({
  String projectId = 'workbench',
  DeployPlatform platform = DeployPlatform.macos,
  DeployJobStatus status = DeployJobStatus.running,
  int? finishedMinutesAgo,
}) {
  final DateTime startedAt = clock.now().subtract(const Duration(seconds: 95));
  return DeployJob(
    jobId: 'install',
    projectId: projectId,
    projectName: projectId,
    platform: platform,
    force: false,
    status: finishedMinutesAgo != null && status == DeployJobStatus.running
        ? DeployJobStatus.succeeded
        : status,
    log: '',
    createdAt: startedAt,
    startedAt: startedAt,
    finishedAt: finishedMinutesAgo == null
        ? null
        : clock.now().subtract(Duration(minutes: finishedMinutesAgo)),
  );
}

class _RealSockets() extends HttpOverrides;

class _LineAgeOfAnUnreachableMac() extends LineAgeAnalysis {
  int measurements = 0;

  @override
  String get title => 'Flutter';

  @override
  bool get comparesRepos => true;

  @override
  Map<String, String>? domainByFile(LineAgeReport report) => null;

  @override
  String? extraCaption(LineAgeReport report) => null;

  @override
  Future<LineAgeReport> analyzeOrCached({
    void Function(LineAgeProgress progress)? onProgress,
    void Function(LineAgeReport partial)? onPartialReport,
  }) async {
    measurements++;
    throw ServerUnreachableException(
      cause: ServerUnreachableCause.homeServerNotReached,
    );
  }

  @override
  void cancel() {}
}

void main() {
  setUpAll(ETheme.loadAssetsForWidgetTests);

  group("the Mac's own app", () {
    // Real sockets, so that the wording is the SDK's own. The widget test
    // binding otherwise swaps in a fake HttpClient.
    Future<void> withRealSockets(
      Future<void> Function(DeployServerClient client) body, {
      void Function(Socket caller)? answer,
    }) async {
      final ServerSocket port = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      final int number = port.port;
      // One that was just free, so nothing listens on it.
      if (answer == null) {
        await port.close();
      } else {
        port.listen(answer);
      }
      await HttpOverrides.runWithHttpOverrides(
        () => body(
          DeployServerClient(
            requestedBy: BuildRequester.workbenchApp,
            route: RouteOnThisMac(
              baseUrl: 'http://127.0.0.1:$number',
              password: 'pw',
            ),
          ),
        ),
        _RealSockets(),
      );
      if (answer != null) await port.close();
    }

    Matcher found(ServerUnreachableCause cause) =>
        isA<ServerUnreachableException>().having(
          (error) => error.cause,
          'cause',
          cause,
        );

    test(
      'a command to a port nothing listens on was never given to anyone',
      () {
        return withRealSockets(
          (client) => expectLater(
            client.evaluateSourceChanges(),
            throwsA(found(ServerUnreachableCause.workbenchNotRunning)),
          ),
        );
      },
    );

    test('a streamed request reports it as unreachable too', () {
      return withRealSockets(
        (client) => expectLater(
          client.watchJson(
            '/repos/line-age',
            (json) => json,
            query: {'fleet': 'true'},
          ),
          emitsError(found(ServerUnreachableCause.workbenchNotRunning)),
        ),
      );
    });

    test('a connection lost before the answer leaves a command unknown, and a '
        'read to be tried again', () {
      return withRealSockets(
        answer: (caller) => caller.listen((_) => caller.destroy()),
        (client) async {
          await expectLater(
            client.evaluateSourceChanges(),
            throwsA(found(ServerUnreachableCause.outcomeUnknown)),
          );
          await expectLater(
            client.listProjects(),
            throwsA(found(ServerUnreachableCause.connectionDropped)),
          );
          // Neither is proof that the daemon is gone.
          expect(client.whyMacIsUnreachable.value, isNull);
        },
      );
    });

    // Each job is made inside its test: its times count back from the clock,
    // and a bundle runs the test minutes after loading this file.
    for (final (situation, jobNow, cause) in [
      (
        'Workbench being installed on the Mac',
        _deployJob,
        ServerUnreachableCause.workbenchRestarting,
      ),
      (
        'Workbench installed on the Mac a minute ago',
        () => _deployJob(finishedMinutesAgo: 1),
        ServerUnreachableCause.workbenchRestarting,
      ),
      (
        'Workbench installed on the Mac an hour ago',
        () => _deployJob(finishedMinutesAgo: 60),
        ServerUnreachableCause.workbenchNotRunning,
      ),
      (
        'a Workbench install still waiting its turn',
        () => _deployJob(status: DeployJobStatus.waiting),
        ServerUnreachableCause.workbenchNotRunning,
      ),
      (
        'a Workbench install that failed',
        () => _deployJob(status: DeployJobStatus.failed, finishedMinutesAgo: 1),
        ServerUnreachableCause.workbenchNotRunning,
      ),
      (
        'Workbench being installed on the iPhone',
        () => _deployJob(platform: DeployPlatform.ios),
        ServerUnreachableCause.workbenchNotRunning,
      ),
      (
        'another app being installed on the Mac',
        () => _deployJob(projectId: 'books'),
        ServerUnreachableCause.workbenchNotRunning,
      ),
    ]) {
      test('a refused connection after $situation is ${cause.name}', () async {
        final DeployJob job = jobNow();
        var macAnswers = true;
        final client = _macApp((request) async {
          if (!macAnswers) throw http.ClientException(_connectionRefused);
          return http.Response(jsonEncode(job.toJson()), 200);
        });
        await client.fetchJob(job.jobId);
        macAnswers = false;

        await expectLater(
          client.checkHealth(),
          throwsA(
            isA<ServerUnreachableException>().having(
              (error) => error.cause,
              'cause',
              cause,
            ),
          ),
        );
        expect(client.whyMacIsUnreachable.value?.cause, cause);
      });
    }
  });

  for (final (picture, width, missing, says) in [
    (
      'home-server-not-reached-iphone',
      null,
      _homeServerNotReached,
      "Can't reach the home server. Away from home, check that Tailscale is on.",
    ),
    (
      'mac-away-iphone',
      null,
      () => _relayRefusal('macAway'),
      'The MacBook is asleep or offline. Last seen 20 min ago.',
    ),
    (
      'mac-away-narrow',
      320.0,
      () => _relayRefusal('macAway'),
      'The MacBook is asleep or offline. Last seen 20 min ago.',
    ),
    (
      'workbench-restarting-iphone',
      null,
      () => _relayRefusal('daemonRestarting'),
      'Workbench on the Mac is restarting.',
    ),
    (
      'password-refused-iphone',
      null,
      () => _relayRefusal('wrongDaemonPassword', status: 401),
      'The phone and the Mac have different passwords. The phone app needs to '
          'be installed again.',
    ),
  ]) {
    testWidgetsAtScreenshotMoment(
      'a job being watched says which part is missing '
      '($picture)',
      (tester) async {
        final DeployJob job = SampleFleetActivity.ongoingDeploy();
        EScreenFixture.ethansIphone.apply(tester);
        tester.view.padding = const FakeViewPadding(
          top: 59 * 3,
          bottom: 34 * 3,
        );
        if (width != null) tester.view.physicalSize = Size(width * 3, 700 * 3);
        var macAnswers = true;
        final session = PhoneSession(
          serverClient: DeployServerClient(
            requestedBy: BuildRequester.iphoneApp,
            route: sampleRouteThroughHomeServer(),
            httpClient: MockClient((request) async {
              if (!macAnswers) return missing();
              final Object? answer = {
                '/projects': {'projects': <Object>[]},
                '/jobs/active': job.toJson(),
                '/jobs/${job.jobId}': job.toJson(),
                '/deploy/queue': const DeployQueue(waiting: []).toJson(),
                '/jobs/history': {'runs': <Object>[]},
                '/runs': {'runs': <Object>[]},
                '/backups': const BackupReport(apps: []).toJson(),
                '/agents': const OpenAgents(agents: []).toJson(),
                '/factory': {
                  'isPaused': false,
                  'warnings': <String>[],
                  'load': 1,
                  'vitalsHistory': [
                    {
                      'at': 0,
                      'load': 1,
                      'memoryUsedGB': 8,
                      'swapUsedGB': 0,
                      'freeDiskGB': 100,
                    },
                  ],
                  'memoryTotalGB': 16,
                  'swapTotalGB': 2,
                  'diskTotalGB': 460,
                  'power': <String, Object?>{},
                  'coreCount': 8,
                  'freeDiskGB': 100,
                  'gpu': {'devicePercent': 0, 'apps': <Object>[]},
                  'owners': <Object>[],
                  'simulators': <Object>[],
                  'releaseTrain': {'riders': <Object>[]},
                  'testRuns': <Object>[],
                  'limits': {'workingFeedbackSessions': 4, 'testRunsAtOnce': 2},
                },
              }[request.url.path.replaceFirst('/mac', '')];
              return answer == null
                  ? http.Response('{}', 404)
                  : http.Response.bytes(
                      utf8.encode(jsonEncode(answer)),
                      200,
                      headers: {
                        'content-type': 'application/json; charset=utf-8',
                      },
                    );
            }),
          ),
        );
        await tester.pumpWidget(
          MacNoticeStrip(
            whyMacIsUnreachable: session.whyMacIsUnreachable,
            child: MaterialApp(
              theme: ETheme.material3Dark,
              debugShowCheckedModeBanner: false,
              home: PhoneHome(
                session: session,
                feedbackService: sampleFeedbackService(),
              ),
            ),
          ),
        );
        Future<void> settleFrames() async {
          for (var frame = 0; frame < 10; frame++) {
            await tester.pump(const Duration(milliseconds: 50));
          }
        }

        await settleFrames();
        await tester.tap(
          find.descendant(
            of: find.byType(ETabBar),
            matching: find.text('Factory'),
          ),
        );
        await settleFrames();
        final Finder deployQueueLink = find.textContaining('Deploy queue');
        await tester.ensureVisible(deployQueueLink);
        await settleFrames();
        await tester.tap(deployQueueLink);
        await settleFrames();
        await tester.tap(find.text(job.projectName).first);
        await settleFrames();
        expect(find.byType(JobScreen), findsOneWidget);
        expect(find.textContaining(says), findsNothing);

        macAnswers = false;
        await tester.pump(const Duration(seconds: 2));
        await settleFrames();

        expect(find.textContaining(says), findsOneWidget);
        expect(find.textContaining('Exception'), findsNothing);
        expect(find.byType(SnackBar), findsNothing);
        expect(tester.takeException(), isNull);
        // The elapsed times move with the clock, so the picture is written with
        // `--update-goldens` and never compared.
        if (autoUpdateGoldenFiles) {
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('../screenshots/job-$picture.png'),
          );
          await tester.pageBack();
          await settleFrames();
          await settleFrames();
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('../screenshots/deploys-$picture.png'),
          );
        }

        macAnswers = true;
        await tester.pump(const Duration(seconds: 2));
        await settleFrames();
        expect(find.textContaining(says), findsNothing);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 10));
      },
    );
  }

  testWidgetsAtScreenshotMoment(
    'Line age says what is missing and can try again',
    (tester) async {
      EScreenFixture.ethansIphone.apply(tester);
      final lineAge = _LineAgeOfAnUnreachableMac();
      await tester.pumpWidget(
        MaterialApp(
          theme: ETheme.material3Dark,
          debugShowCheckedModeBanner: false,
          home: LineAgeScreen(analysis: lineAge),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text("Can't reach the home server."), findsOneWidget);
      expect(find.textContaining('Exception'), findsNothing);
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile(
          '../screenshots/line-age-home-server-not-reached.png',
        ),
      );

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(lineAge.measurements, 2);
    },
  );

  testWidgetsAtScreenshotMoment('a listed project list says the Mac is away '
      'until a check gets through', (tester) async {
    EScreenFixture.ethansIphone.apply(tester);
    final SampleCheckouts checkouts = (await tester.runAsync(
      SampleCheckouts.create,
    ))!;
    addTearDown(checkouts.delete);
    var macAnswers = true;
    final session = PhoneSession(
      serverClient: DeployServerClient(
        requestedBy: BuildRequester.iphoneApp,
        route: sampleRouteThroughHomeServer(),
        httpClient: MockClient((request) async {
          if (!macAnswers) return _relayRefusal('macAway');
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'projects': [
                  for (final project in checkouts.projects) project.toJson(),
                ],
              }),
            ),
            200,
          );
        }),
      ),
    );
    addTearDown(session.close);
    await tester.pumpWidget(
      MacNoticeStrip(
        whyMacIsUnreachable: session.whyMacIsUnreachable,
        child: MaterialApp(
          theme: ETheme.material3Dark,
          debugShowCheckedModeBanner: false,
          home: ProjectsScreen(trigger: session.deployTrigger),
        ),
      ),
    );
    await tester.pump();
    await checkouts.precacheIcons(tester);
    await tester.pump(const Duration(milliseconds: 50));

    macAnswers = false;
    await tester.pump(const Duration(seconds: 30));
    await tester.pump(const Duration(seconds: 2));

    expect(
      find.textContaining(ServerUnreachableCause.macAway.headline),
      findsOneWidget,
    );
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('books'), findsOneWidget);
    // Never counted is not the same as nothing to commit.
    expect(find.text('all clean'), findsNothing);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../screenshots/projects-mac-away.png'),
    );

    macAnswers = true;
    await tester.pump(const Duration(seconds: 30));
    await tester.pump(const Duration(seconds: 2));

    expect(
      find.textContaining(ServerUnreachableCause.macAway.headline),
      findsNothing,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    // Sampling an app icon's color leaves a timeout running.
    await tester.pump(const Duration(seconds: 5));
  });
}
