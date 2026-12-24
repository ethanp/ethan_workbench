import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/phone/deploy_http_client.dart';
import 'package:workbench/phone/phone_session.dart';
import 'package:workbench/phone/server_sign_in_screen.dart';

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
    baseUrl: 'http://macbook-air-2.local:8787',
    httpClient: MockClient(
      (request) async => throw http.ClientException(clientErrorMessage),
    ),
  );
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
}
