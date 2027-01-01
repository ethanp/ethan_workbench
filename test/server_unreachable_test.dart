import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
import 'package:workbench/phone/mac_unreachable_strip.dart';
import 'package:workbench/phone/phone_home.dart';
import 'package:workbench/phone/phone_session.dart';
import 'package:workbench/phone/server_sign_in_screen.dart';
import 'package:workbench/projects/projects_screen.dart';

import 'support/feedback_service_sample.dart';
import 'support/projects_screen_sample.dart';

const String _hostLookupFailure =
    "ClientException with SocketException: Failed host lookup: "
    "'macbook-air-2.local' (OS Error: nodename nor servname provided, or not "
    'known, errno = 8), uri=http://macbook-air-2.local:8787/projects';

const String _connectionRefused =
    'ClientException with SocketException: Connection refused '
    '(OS Error: Connection refused, errno = 61), '
    'uri=http://macbook-air-2.local:8787/projects';

DeployServerClient _clientFailingWith(String clientErrorMessage) {
  return DeployServerClient(
    requestedBy: BuildRequester.iphoneApp,
    baseUrl: 'http://macbook-air-2.local:8787',
    httpClient: MockClient(
      (request) async => throw http.ClientException(clientErrorMessage),
    ),
  );
}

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

/// Event streams open sockets of their own; here they stay unanswered, so only
/// the mocked requests say whether the Mac is there.
class _UnansweredStreams() extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _SilentHttpClient();
}

class _SilentHttpClient() implements HttpClient {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      invocation.memberName == #openUrl
      ? Completer<HttpClientRequest>().future
      : null;
}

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
      cause: ServerUnreachableCause.macNotFound,
      address: Uri.parse('http://macbook-air-2.local:8787'),
    );
  }

  @override
  void cancel() {}
}

void main() {
  setUpAll(ETheme.loadAssetsForWidgetTests);

  group('a Mac that cannot be reached', () {
    test('an unresolvable host name means the Mac was not found', () {
      expect(
        ServerUnreachableCause.fromClientErrorMessage(_hostLookupFailure),
        ServerUnreachableCause.macNotFound,
      );
    });

    test('the client giving up on a silent Mac means it was not found', () {
      // A real socket, so the wording is the SDK's own. 192.0.2.1 is reserved
      // for documentation and answers nothing.
      // The widget test binding otherwise swaps in a fake HttpClient.
      final HttpClient realSocketClient = HttpOverrides.runWithHttpOverrides(
        HttpClient.new,
        _RealSockets(),
      )..connectionTimeout = const Duration(milliseconds: 1);
      final client = DeployServerClient(
        requestedBy: BuildRequester.iphoneApp,
        baseUrl: 'http://192.0.2.1:8787',
        httpClient: IOClient(realSocketClient),
      );
      expect(
        client.evaluateSourceChanges(),
        throwsA(
          isA<ServerUnreachableException>().having(
            (error) => error.cause,
            'cause',
            ServerUnreachableCause.macNotFound,
          ),
        ),
      );
    });

    test('a streamed request reports it as unreachable too', () async {
      // Streams open their own connections, so this needs a real socket. The
      // port is one that was just free, so nothing listens on it.
      final ServerSocket freePort = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      final int port = freePort.port;
      await freePort.close();
      final client = DeployServerClient(
        requestedBy: BuildRequester.iphoneApp,
        baseUrl: 'http://127.0.0.1:$port',
      );
      await HttpOverrides.runWithHttpOverrides(
        () => expectLater(
          client.watchJson('/repos/line-age', query: {'fleet': 'true'}),
          emitsError(
            isA<ServerUnreachableException>().having(
              (error) => error.cause,
              'cause',
              ServerUnreachableCause.workbenchNotRunning,
            ),
          ),
        ),
        _RealSockets(),
      );
    });

    test('a refused connection means Workbench is not running', () {
      expect(
        ServerUnreachableCause.fromClientErrorMessage(_connectionRefused),
        ServerUnreachableCause.workbenchNotRunning,
      );
    });

    test('other client failures are not called unreachable', () {
      expect(
        ServerUnreachableCause.fromClientErrorMessage(
          'Redirect limit exceeded',
        ),
        isNull,
      );
    });

    test('every request through the client reports it as unreachable', () {
      expect(
        _clientFailingWith(_hostLookupFailure).listProjects(),
        throwsA(
          isA<ServerUnreachableException>()
              .having(
                (error) => error.cause,
                'cause',
                ServerUnreachableCause.macNotFound,
              )
              .having(
                (error) => error.message,
                'message',
                "Can't reach the Mac.",
              ),
        ),
      );
    });

    test('an unrelated client failure passes through untouched', () {
      expect(
        _clientFailingWith('Redirect limit exceeded').listProjects(),
        throwsA(isA<http.ClientException>()),
      );
    });

    test(
      'a refused connection says Workbench is not running until it answers',
      () async {
        var macAnswers = false;
        final client = DeployServerClient(
          requestedBy: BuildRequester.iphoneApp,
          baseUrl: 'http://macbook-air-2.local:8787',
          httpClient: MockClient((request) async {
            if (!macAnswers) throw http.ClientException(_connectionRefused);
            return http.Response('{}', 200);
          }),
        );
        await expectLater(
          client.checkHealth(),
          throwsA(isA<ServerUnreachableException>()),
        );
        expect(
          client.whyMacIsUnreachable.value,
          ServerUnreachableCause.workbenchNotRunning,
        );

        macAnswers = true;
        await client.checkHealth();
        expect(client.whyMacIsUnreachable.value, isNull);
      },
    );

    test('a connection that drops mid-answer is neither a raw client error '
        'nor proof the Mac is gone', () async {
      final client = DeployServerClient(
        requestedBy: BuildRequester.iphoneApp,
        baseUrl: 'http://macbook-air-2.local:8787',
        httpClient: MockClient.streaming(
          (request, body) async => http.StreamedResponse(
            Stream.error(
              http.ClientException('Connection closed while receiving data'),
            ),
            200,
          ),
        ),
      );
      await expectLater(
        client.listProjects(),
        throwsA(
          isA<ServerUnreachableException>().having(
            (error) => error.cause,
            'cause',
            ServerUnreachableCause.connectionDropped,
          ),
        ),
      );
      expect(client.whyMacIsUnreachable.value, isNull);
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
        final client = DeployServerClient(
          requestedBy: BuildRequester.iphoneApp,
          baseUrl: 'http://macbook-air-2.local:8787',
          httpClient: MockClient((request) async {
            if (!macAnswers) throw http.ClientException(_connectionRefused);
            return http.Response(jsonEncode(job.toJson()), 200);
          }),
        );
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
        expect(client.whyMacIsUnreachable.value, cause);
      });
    }

    test('a Mac that is not found is not called restarting', () async {
      var macAnswers = true;
      final client = DeployServerClient(
        requestedBy: BuildRequester.iphoneApp,
        baseUrl: 'http://macbook-air-2.local:8787',
        httpClient: MockClient((request) async {
          if (!macAnswers) throw http.ClientException(_hostLookupFailure);
          return http.Response(jsonEncode(_deployJob().toJson()), 200);
        }),
      );
      await client.fetchJob('install');
      macAnswers = false;

      await expectLater(
        client.checkHealth(),
        throwsA(isA<ServerUnreachableException>()),
      );
      expect(
        client.whyMacIsUnreachable.value,
        ServerUnreachableCause.macNotFound,
      );
    });

    testWidgetsAtScreenshotMoment(
      'a Mac that stops answering at all is not found',
      (tester) async {
        final client = DeployServerClient(
          requestedBy: BuildRequester.iphoneApp,
          baseUrl: 'http://macbook-air-2.local:8787',
          httpClient: MockClient(
            (request) => Completer<http.Response>().future,
          ),
        );
        final poll = expectLater(
          client.fetchActiveJob(),
          throwsA(isA<TimeoutException>()),
        );
        await tester.pump(const Duration(seconds: 9));
        await poll;
        expect(
          client.whyMacIsUnreachable.value,
          ServerUnreachableCause.macNotFound,
        );
      },
    );
  });

  for (final (picture, width, watchedJob, cause) in [
    (
      'unreachable-iphone',
      null,
      SampleFleetActivity.ongoingDeploy,
      ServerUnreachableCause.workbenchNotRunning,
    ),
    (
      'unreachable-narrow',
      320.0,
      SampleFleetActivity.ongoingDeploy,
      ServerUnreachableCause.workbenchNotRunning,
    ),
    (
      'restarting-iphone',
      null,
      _deployJob,
      ServerUnreachableCause.workbenchRestarting,
    ),
    (
      'restarting-narrow',
      320.0,
      _deployJob,
      ServerUnreachableCause.workbenchRestarting,
    ),
  ]) {
    testWidgetsAtScreenshotMoment(
      'a job being watched says why Workbench stopped answering '
      '($picture)',
      (tester) async {
        final DeployJob job = watchedJob();
        EScreenFixture.ethansIphone.apply(tester);
        tester.view.padding = const FakeViewPadding(
          top: 59 * 3,
          bottom: 34 * 3,
        );
        if (width != null) tester.view.physicalSize = Size(width * 3, 700 * 3);
        SharedPreferences.setMockInitialValues({
          'deploy_server_password': 'password',
        });
        final HttpOverrides? testSockets = HttpOverrides.current;
        HttpOverrides.global = _UnansweredStreams();
        addTearDown(() => HttpOverrides.global = testSockets);
        var macAnswers = true;
        final session = PhoneSession(
          serverClient: DeployServerClient(
            requestedBy: BuildRequester.iphoneApp,
            baseUrl: 'http://macbook-air-2.local:8787',
            httpClient: MockClient((request) async {
              if (!macAnswers) throw http.ClientException(_connectionRefused);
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
              }[request.url.path];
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
          MacUnreachableStrip(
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
        expect(find.textContaining(cause.stripMessage!), findsNothing);

        macAnswers = false;
        await tester.pump(const Duration(seconds: 2));
        await settleFrames();

        expect(find.textContaining(cause.stripMessage!), findsOneWidget);
        expect(find.textContaining("Can't reach"), findsNothing);
        expect(find.textContaining('Exception'), findsNothing);
        expect(find.byType(SnackBar), findsNothing);
        expect(tester.takeException(), isNull);
        // The elapsed times move with the clock, so the picture is written with
        // `--update-goldens` and never compared.
        if (autoUpdateGoldenFiles) {
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('../screenshots/job-mac-$picture.png'),
          );
          await tester.pageBack();
          await settleFrames();
          await settleFrames();
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('../screenshots/deploys-mac-$picture.png'),
          );
        }

        macAnswers = true;
        await tester.pump(const Duration(seconds: 2));
        await settleFrames();
        expect(find.textContaining(cause.stripMessage!), findsNothing);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 10));
      },
    );
  }

  testWidgetsAtScreenshotMoment(
    'Line age says the Mac is unreachable and can try again',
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

      expect(find.text("Can't reach the Mac."), findsOneWidget);
      expect(find.textContaining('Exception'), findsNothing);
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../screenshots/line-age-mac-not-found.png'),
      );

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(lineAge.measurements, 2);
    },
  );

  group('sign-in screen with the Mac unreachable', () {
    Future<void> signInAgainst(WidgetTester tester, String clientError) async {
      EScreenFixture.ethansIphone.apply(tester);
      final session = PhoneSession(
        serverClient: _clientFailingWith(clientError),
      );
      addTearDown(session.close);
      await tester.pumpWidget(
        MaterialApp(
          theme: ETheme.material3Dark,
          debugShowCheckedModeBanner: false,
          home: ServerSignInScreen(session: session, onSignedIn: () {}),
        ),
      );
      await tester.enterText(find.byType(TextField), 'pw');
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
    }

    testWidgetsAtScreenshotMoment('explains that the Mac was not found', (
      tester,
    ) async {
      await signInAgainst(tester, _hostLookupFailure);

      expect(find.text("Can't reach the Mac."), findsOneWidget);
      expect(find.textContaining('asleep or off'), findsOneWidget);
      expect(find.textContaining('SocketException'), findsNothing);
      expect(find.textContaining('errno'), findsNothing);
      final List<String> truncated = [
        for (final RenderParagraph paragraph in tester.renderObjectList(
          find.byType(RichText),
        ))
          if (paragraph.didExceedMaxLines) paragraph.text.toPlainText(),
      ];
      expect(truncated, isEmpty);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../screenshots/sign-in-mac-not-found.png'),
      );
    });

    testWidgetsAtScreenshotMoment('explains that Workbench is not running', (
      tester,
    ) async {
      await signInAgainst(tester, _connectionRefused);

      expect(find.text("Workbench isn't running on the Mac."), findsOneWidget);
      expect(find.textContaining('Open Workbench on the Mac'), findsOneWidget);
    });
  });

  testWidgetsAtScreenshotMoment(
    'a listed project list says the Mac cannot be reached '
    'until a check gets through',
    (tester) async {
      EScreenFixture.ethansIphone.apply(tester);
      final SampleCheckouts checkouts = (await tester.runAsync(
        SampleCheckouts.create,
      ))!;
      addTearDown(checkouts.delete);
      var macAnswers = true;
      final session = PhoneSession(
        serverClient: DeployServerClient(
          requestedBy: BuildRequester.iphoneApp,
          baseUrl: 'http://macbook-air-2.local:8787',
          httpClient: MockClient((request) async {
            if (!macAnswers) {
              throw http.ClientException(_hostLookupFailure);
            }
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
        MacUnreachableStrip(
          whyMacIsUnreachable: session.whyMacIsUnreachable,
          child: MaterialApp(
            theme: ETheme.material3Dark,
            debugShowCheckedModeBanner: false,
            home: ProjectsScreen(trigger: session.deployTrigger()),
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
        find.textContaining(ServerUnreachableCause.macNotFound.stripMessage!),
        findsOneWidget,
      );
      expect(find.text("Can't reach the Mac."), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('books'), findsOneWidget);
      // Never counted is not the same as nothing to commit.
      expect(find.text('all clean'), findsNothing);
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../screenshots/projects-mac-not-found.png'),
      );

      macAnswers = true;
      await tester.pump(const Duration(seconds: 30));
      await tester.pump(const Duration(seconds: 2));

      expect(
        find.textContaining(ServerUnreachableCause.macNotFound.stripMessage!),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      // Sampling an app icon's color leaves a timeout running.
      await tester.pump(const Duration(seconds: 5));
    },
  );
}
