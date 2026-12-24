import 'dart:convert';
import 'dart:io';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/build/build_requester.dart';
import 'package:workbench/line_age/line_age_analysis.dart';
import 'package:workbench/line_age/line_age_report.dart';
import 'package:workbench/line_age/line_age_screen.dart';
import 'package:workbench/phone/deploy_http_client.dart';
import 'package:workbench/phone/phone_session.dart';
import 'package:workbench/phone/server_sign_in_screen.dart';
import 'package:workbench/projects/projects_screen.dart';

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
          'Connection reset by peer',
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
        _clientFailingWith('Connection reset by peer').listProjects(),
        throwsA(isA<http.ClientException>()),
      );
    });
  });

  testWidgets('Line age says the Mac is unreachable and can try again', (
    tester,
  ) async {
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
  });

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

    testWidgets('explains that the Mac was not found', (tester) async {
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

    testWidgets('explains that Workbench is not running', (tester) async {
      await signInAgainst(tester, _connectionRefused);

      expect(find.text("Workbench isn't running on the Mac."), findsOneWidget);
      expect(find.textContaining('Open Workbench on the Mac'), findsOneWidget);
    });
  });

  testWidgets('a listed project list says the Mac stopped answering until a '
      'check gets through', (tester) async {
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
      MaterialApp(
        theme: ETheme.material3Dark,
        debugShowCheckedModeBanner: false,
        home: ProjectsScreen(
          trigger: session.deployTrigger(),
          monitorsMacPower: false,
        ),
      ),
    );
    await tester.pump();
    await checkouts.precacheIcons(tester);
    await tester.pump(const Duration(milliseconds: 50));

    macAnswers = false;
    await tester.pump(const Duration(seconds: 30));
    await tester.pump(const Duration(seconds: 2));

    expect(find.text("Can't reach the Mac."), findsOneWidget);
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
    await tester.tap(find.text('Try again'));
    await tester.pump(const Duration(seconds: 2));

    expect(find.text("Can't reach the Mac."), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    // Sampling an app icon's color leaves a timeout running.
    await tester.pump(const Duration(seconds: 5));
  });
}
