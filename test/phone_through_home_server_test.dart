import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shelf/shelf.dart';
import 'package:workbench/build/build_requester.dart';
import 'package:workbench/mac_link/mac_link.dart';
import 'package:workbench/phone/daemon_events_follower.dart';
import 'package:workbench/phone/deploy_http_client.dart';
import 'package:workbench/phone/route_to_daemon.dart';
import 'package:workbench/phone/server_request_exception.dart';
import 'package:workbench/server/deploy_http_sse.dart';
import 'package:workbench/server/password_auth_middleware.dart';
import 'package:workbench/server/request_logging.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/version_skew/known_names.dart';
import 'package:workbench/version_skew/version_skew_watch.dart';
import 'package:workbench/version_skew/workbench_version.dart';

import 'support/feedback_service_process.dart';
import 'support/route_through_home_server_sample.dart';

const _daemonPassword = 'daemon password';

TypeMatcher<ServerUnreachableException> _unreachable(
  ServerUnreachableCause cause,
) => isA<ServerUnreachableException>().having(
  (error) => error.cause,
  'cause',
  cause,
);

void main() {
  group('over the real relay', () {
    late FeedbackServiceProcess service;
    late MacLink macLink;
    late DeployServerClient phone;

    /// What the daemon answers, by path.
    late Map<String, FutureOr<Response> Function(Request request)> answers;
    final clients = <DeployServerClient>[];

    Future<void> until(
      FutureOr<bool> Function() holds, {
      required String what,
    }) async {
      final deadline = DateTime.now().add(const Duration(seconds: 15));
      while (!await holds()) {
        if (DateTime.now().isAfter(deadline)) fail('Never: $what');
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    Future<void> untilConnected() => until(
      () async => (await service.served('/mac-link'))['isConnected'] == true,
      what: 'the Mac is connected',
    );

    MacLink linkOfMac() => MacLink(
      serviceUrls: [service.url],
      feedbackPassword: FeedbackServiceProcess.password,
      daemonPassword: _daemonPassword,
      firstRedialAfter: const Duration(milliseconds: 10),
      handler: const Pipeline()
          .addMiddleware(quietRequestLog())
          .addMiddleware(passwordAuthMiddleware())
          .addHandler(
            (request) =>
                answers[request.requestedUri.path]?.call(request) ??
                Response.notFound('{}'),
          ),
    );

    DeployServerClient phoneWith({
      String feedbackPassword = FeedbackServiceProcess.password,
      String daemonPassword = _daemonPassword,
    }) {
      final Uri address = Uri.parse(service.url);
      final client = DeployServerClient(
        requestedBy: BuildRequester.iphoneApp,
        route: RouteThroughHomeServer(
          homeServer: BackendHostResolver(
            candidates: [address.host],
            probePort: address.port,
          ),
          port: address.port,
          feedbackPassword: feedbackPassword,
          daemonPassword: daemonPassword,
        ),
      );
      clients.add(client);
      return client;
    }

    setUp(() async {
      dotenv.loadFromString(envString: 'SERVER_PASSWORD=$_daemonPassword');
      answers = {};
      appLogBuffer.clear();
      service = await FeedbackServiceProcess.start();
      macLink = linkOfMac()..start();
      await untilConnected();
      phone = phoneWith();
    });

    tearDown(() async {
      for (final client in clients) {
        client.close();
      }
      clients.clear();
      await macLink.stop();
      await service.stop();
    });

    test("the Mac's version reaches the phone as its own, and is still known "
        'once the Mac is away', () async {
      final VersionSkewWatch watchBefore = VersionSkewWatch.ofThisApp;
      addTearDown(() => VersionSkewWatch.ofThisApp = watchBefore);
      final watch = VersionSkewWatch(
        reader: WorkbenchProgram.iphoneApp,
        ownVersion: () => WorkbenchVersion.tryParse('1798800000'),
      );
      VersionSkewWatch.ofThisApp = watch;
      answers['/plans'] = (_) => Response.ok(
        jsonEncode({'plans': <dynamic>[]}),
        headers: {WorkbenchVersion.headerName: '1798800060'},
      );
      bool isMacVersionKnown() => watch.reportLines.any(
        (line) => line.startsWith("The Mac's") && line.contains('1798800060'),
      );

      await phone.getJson('/plans', (json) => json);
      expect(isMacVersionKnown(), isTrue);
      expect(
        () => watch.read(
          AnswerWriter.mac,
          () => DeployPlatform.values.named('watch'),
        ),
        throwsA(
          isA<UnreadableAnswer>().having(
            (error) => error.skew,
            'skew',
            const VersionSkew(
              older: WorkbenchProgram.iphoneApp,
              newer: WorkbenchProgram.mac,
            ),
          ),
        ),
      );

      await macLink.stop();
      await until(
        () async => (await service.served('/mac-link'))['isConnected'] == false,
        what: 'the Mac is away',
      );
      await expectLater(
        phone.getJson('/plans', (json) => json),
        throwsA(isA<ServerUnreachableException>()),
      );
      expect(isMacVersionKnown(), isTrue);
    });

    test('a read is answered by the daemon, which logs the route', () async {
      answers['/repos/changes'] = (request) => Response.ok(
        jsonEncode({'repoId': request.url.queryParameters['repoId']}),
      );

      expect(
        await phone.getJson(
          '/repos/changes',
          (json) => json,
          query: {'repoId': 'a b&c'},
        ),
        {'repoId': 'a b&c'},
      );
      expect(phone.whyMacIsUnreachable.value, isNull);
      expect(
        appLogBuffer.entries.map((entry) => entry.formattedText),
        contains(contains('/repos/changes through the home server')),
      );
    });

    test('a command with the Mac away fails at once, says since when, and is '
        'not carried out later', () async {
      var deploysStarted = 0;
      answers['/runs/stop'] = (_) {
        deploysStarted++;
        return Response.ok('{}');
      };
      await macLink.stop();
      await until(
        () async => (await service.served('/mac-link'))['isConnected'] == false,
        what: 'the Mac is away',
      );

      await expectLater(
        phone.stopLocalRun(projectId: 'books', deviceKey: 'macos'),
        throwsA(
          _unreachable(ServerUnreachableCause.macAway).having(
            (error) => '$error',
            'what it says',
            'The MacBook is asleep or offline. Last seen just now.',
          ),
        ),
      );
      expect(
        phone.whyMacIsUnreachable.value?.cause,
        ServerUnreachableCause.macAway,
      );

      macLink = linkOfMac()..start();
      await untilConnected();
      answers['/plans'] = (_) => Response.ok('{"plans":[]}');
      await phone.fetchPlans();
      expect(deploysStarted, 0);
      expect(phone.whyMacIsUnreachable.value, isNull);
    });

    test('a restarting daemon is told apart from a Mac away', () async {
      macLink.announceRestart();
      await macLink.stop();
      await until(
        () async => (await service.served('/mac-link'))['isConnected'] == false,
        what: 'the daemon is gone',
      );
      await expectLater(
        phone.fetchPlans(),
        throwsA(_unreachable(ServerUnreachableCause.workbenchRestarting)),
      );
    });

    test('a command whose connection drops midway has an unknown outcome, and '
        'is sent once', () async {
      var received = 0;
      final arrived = Completer<void>();
      answers['/deploy'] = (_) {
        received++;
        arrived.complete();
        return Completer<Response>().future;
      };
      final Future<void> command = expectLater(
        phone.postJson('/deploy', const {}, (json) => json),
        throwsA(
          _unreachable(
            ServerUnreachableCause.outcomeUnknown,
          ).having((error) => error.message, 'message', contains('not known')),
        ),
      );
      await arrived.future;
      await macLink.stop();
      await command;
      expect(received, 1);
      // Losing one connection does not show that the Mac is gone.
      expect(phone.whyMacIsUnreachable.value, isNull);
    });

    test('a daemon password that differs means installing again', () async {
      await expectLater(
        phoneWith(daemonPassword: 'an older one').fetchPlans(),
        throwsA(
          _unreachable(ServerUnreachableCause.daemonPasswordRefused).having(
            (error) => error.message,
            'message',
            'The phone and the Mac have different passwords. The phone app '
                'needs to be installed again.',
          ),
        ),
      );
    });

    test(
      'a feedback password that differs is the home server refusing',
      () async {
        await expectLater(
          phoneWith(feedbackPassword: 'an older one').fetchPlans(),
          throwsA(
            _unreachable(ServerUnreachableCause.homeServerPasswordRefused),
          ),
        );
      },
    );

    test(
      'a refusal by the daemon itself is not the connection failing',
      () async {
        answers['/plans'] = (_) => Response(503, body: '{"error":"Busy"}');
        await expectLater(
          phone.fetchPlans(),
          throwsA(
            isA<ServerRequestException>()
                .having((error) => error.message, 'message', 'Busy')
                .having((error) => error.statusCode, 'statusCode', 503),
          ),
        );
      },
    );

    test('a stream opens again by itself after the Mac was away, one at a '
        'time', () async {
      var open = 0;
      var mostOpen = 0;
      var opened = 0;
      answers['/runs/events'] = (_) {
        late final StreamController<List<int>> events;
        events = StreamController(
          onListen: () {
            open++;
            if (open > mostOpen) mostOpen = open;
            events.add(utf8.encode('data: {"opened":${++opened}}\n\n'));
          },
          onCancel: () => open--,
        );
        return DeployHttpSse.of(events.stream);
      };
      final received = <Object?>[];
      final follower = DaemonEventsFollower<Map<String, dynamic>>(
        name: 'Runs',
        open: () =>
            phone.watchJson('/runs/events', (json) => json, query: const {}),
        onEvent: (event) => received.add(event['opened']),
      )..start();
      await until(() => received.length == 1, what: 'the first event');

      await macLink.stop();
      await until(() => open == 0, what: 'the first stream ended');
      macLink = linkOfMac()..start();
      await until(() => received.length == 2, what: 'an event after that');

      follower.reopen();
      await until(() => received.length == 3, what: 'an event once reopened');
      await until(() => open == 1, what: 'the one before was let go');

      follower.stop();
      await until(() => open == 0, what: 'nothing is followed');
      expect(received, [1, 2, 3]);
      // The daemon hears that one is over just after the next is opened.
      expect(mostOpen, lessThanOrEqualTo(2));
    });
  });

  group('which address of the home server', () {
    late Set<String> answering;
    late List<String> askedHosts;
    late DeployServerClient phone;

    setUp(() {
      answering = {};
      askedHosts = [];
      phone = DeployServerClient(
        requestedBy: BuildRequester.iphoneApp,
        route: sampleRouteThroughHomeServer(
          hosts: const ['home.test', 'tailscale.test'],
          answeringHosts: () => answering,
        ),
        httpClient: MockClient((request) async {
          askedHosts.add(request.url.host);
          expect(request.url.path, '/mac/health');
          if (!answering.contains(request.url.host)) {
            throw http.ClientException('Failed host lookup', request.url);
          }
          return http.Response('{}', 200);
        }),
      );
    });

    test('follows the phone away from home and back', () async {
      answering = {'tailscale.test'};
      await phone.checkHealth();
      await phone.checkHealth();
      answering = {'home.test'};
      await phone.checkHealth();

      expect(askedHosts, [
        'home.test',
        'tailscale.test',
        'tailscale.test',
        'tailscale.test',
        'home.test',
      ]);
    });

    test('neither answering is the home server out of reach', () async {
      await expectLater(
        phone.checkHealth(),
        throwsA(
          _unreachable(ServerUnreachableCause.homeServerNotReached).having(
            (error) => error.message,
            'message',
            "Can't reach the home server. Away from home, check that "
                'Tailscale is on.',
          ),
        ),
      );
    });
  });

  test('the same read asked again while it waits is sent once, and not after a '
      'command', () async {
    final waiting = <Completer<http.Response>>[];
    final phone = DeployServerClient(
      requestedBy: BuildRequester.iphoneApp,
      route: sampleRouteThroughHomeServer(),
      httpClient: MockClient((request) {
        if (request.method == 'POST') {
          return Future.value(http.Response('{}', 200));
        }
        final answer = Completer<http.Response>();
        waiting.add(answer);
        return answer.future;
      }),
    );
    final List<Future<void>> polls = [
      for (var poll = 0; poll < 5; poll++)
        phone.getJson('/plans', (json) => json),
    ];
    await pumpEventQueue();
    expect(waiting, hasLength(1));

    await phone.postJson('/repos/commit', const {}, (json) => json);
    polls.add(phone.getJson('/plans', (json) => json));
    await pumpEventQueue();
    expect(waiting, hasLength(2));

    for (final answer in waiting) {
      answer.complete(http.Response('{}', 200));
    }
    await Future.wait(polls);
  });

  test('a device that asks directly is named in the log once an hour, even '
      'for a quiet poll', () async {
    appLogBuffer.clear();
    final Handler daemon = const Pipeline()
        .addMiddleware(quietRequestLog())
        .addHandler((_) => Response.ok('{}'));
    Request from(String address) => Request(
      'GET',
      Uri.parse('http://mac.test/runs'),
      headers: const {BuildRequester.headerName: BuildRequester.iphoneApp},
      context: {'shelf.io.connection_info': _ConnectionFrom(address)},
    );
    await daemon(from('127.0.0.1'));
    await daemon(from('203.0.113.7'));
    await daemon(from('203.0.113.7'));

    final List<String> lines = [
      for (final entry in appLogBuffer.entries) entry.formattedText,
    ];
    expect(lines, hasLength(1));
    expect(lines.single, contains('directly from another device'));
    expect(lines.single, contains('iPhone app at 203.0.113.7'));
  });
}

class _ConnectionFrom(final String _address) implements HttpConnectionInfo {
  @override
  InternetAddress get remoteAddress => InternetAddress(_address);

  @override
  int get remotePort => 50000;

  @override
  int get localPort => 8787;
}
