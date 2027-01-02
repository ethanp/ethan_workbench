import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shelf/shelf.dart';
import 'package:workbench/mac_link/mac_link.dart';
import 'package:workbench/mac_link/mac_link_frame.dart';
import 'package:workbench/mac_link/mac_link_outlet.dart';
import 'package:workbench/mac_link/mac_link_socket.dart';
import 'package:workbench/server/password_auth_middleware.dart';

import '../support/feedback_service_process.dart';
import '../support/wait_until.dart';

/// The real service and the real daemon end, over loopback. Only what the
/// daemon answers is a stand-in, behind the daemon's own password check.
void main() {
  const daemonPassword = 'daemon password';
  late FeedbackServiceProcess service;
  late MacLink macLink;
  late http.Client caller;

  /// What the daemon answers, by path.
  late Map<String, FutureOr<Response> Function(Request request)> answers;

  Future<Map<String, dynamic>> linkStatus() => service.served('/mac-link');

  Future<void> untilConnected() => until(
    () async => (await linkStatus())['isConnected'] == true,
    what: 'the Mac is connected',
  );

  MacLink linkTo(FeedbackServiceProcess service) => MacLink(
    serviceUrls: [service.url],
    feedbackPassword: FeedbackServiceProcess.password,
    daemonPassword: daemonPassword,
    firstRedialAfter: const Duration(milliseconds: 10),
    handler: const Pipeline()
        .addMiddleware(passwordAuthMiddleware())
        .addHandler(
          (request) =>
              answers[request.requestedUri.path]?.call(request) ??
              Response.notFound('{}'),
        ),
  );

  http.Request asking(
    String method,
    String path, {
    String? password = daemonPassword,
    String feedbackPassword = FeedbackServiceProcess.password,
    List<int> body = const [],
  }) => http.Request(method, Uri.parse('${service.url}/mac$path'))
    ..headers.addAll({
      'Authorization': 'Bearer $feedbackPassword',
      MacLinkHttp.daemonPasswordHeader: ?password,
    })
    ..bodyBytes = body;

  Future<http.Response> ask(http.Request request) async =>
      http.Response.fromStream(await caller.send(request));

  String? reasonOf(http.Response refusal) =>
      (jsonDecode(refusal.body) as Map<String, dynamic>)['reason'] as String?;

  setUp(() async {
    dotenv.loadFromString(envString: 'SERVER_PASSWORD=$daemonPassword');
    answers = {};
    service = await FeedbackServiceProcess.start();
    caller = http.Client();
    macLink = linkTo(service)..start();
    await untilConnected();
  });

  tearDown(() async {
    caller.close();
    await macLink.stop();
    await service.stop();
  });

  test('a GET is answered as the daemon answers it', () async {
    late Request received;
    answers['/projects'] = (request) {
      received = request;
      return Response(
        203,
        body: '{"projects":["é"]}',
        headers: {'content-type': 'application/json', 'x-of-daemon': 'yes'},
      );
    };

    final http.Response answer = await ask(
      asking('GET', '/projects?name=a%20b%26c'),
    );

    expect(answer.statusCode, 203);
    expect(utf8.decode(answer.bodyBytes), '{"projects":["é"]}');
    expect(answer.headers['x-of-daemon'], 'yes');
    expect(received.url.queryParameters, {'name': 'a b&c'});
    expect(received.headers['authorization'], 'Bearer $daemonPassword');
    expect(
      received.headers.values.join(),
      isNot(contains(FeedbackServiceProcess.password)),
    );
  });

  test('a POST larger than a window arrives whole', () async {
    final sent = Uint8List.fromList([
      for (var at = 0; at < MacLinkOutlet.window * 3; at++) at % 251,
    ]);
    answers['/deploy'] = (request) async {
      final received = BytesBuilder();
      await request.read().forEach(received.add);
      return Response.ok(received.takeBytes());
    };

    final http.Response answer = await ask(
      asking('POST', '/deploy', body: sent),
    );

    expect(answer.bodyBytes, sent);
  });

  test(
    'a command answered before its body is read is still answered',
    () async {
      answers['/deploy'] = (_) => Response(409, body: 'busy');

      final http.Response answer = await ask(
        asking('POST', '/deploy', body: Uint8List(MacLinkOutlet.window * 3)),
      );

      expect((answer.statusCode, answer.body), (409, 'busy'));
    },
  );

  test('a binary body of unknown length arrives whole', () async {
    final picture = Uint8List.fromList([
      for (var at = 0; at < MacLinkOutlet.window * 2 + 7; at++) at % 256,
    ]);
    answers['/picture'] = (_) => Response.ok(
      Stream.value(picture),
      headers: {'content-type': 'image/png'},
    );

    final http.Response answer = await ask(asking('GET', '/picture'));

    expect(answer.bodyBytes, picture);
  });

  test('answers without a body end', () async {
    answers['/nothing'] = (_) => Response(204);
    answers['/head'] = (_) =>
        Response.ok(null, headers: {'content-length': '12'});

    expect((await ask(asking('GET', '/nothing'))).statusCode, 204);
    expect((await ask(asking('HEAD', '/head'))).statusCode, 200);
  });

  test('a handler that throws is an error, and the link stays', () async {
    answers['/broken'] = (_) => throw StateError('broken');

    expect((await ask(asking('GET', '/broken'))).statusCode, 500);
    expect((await ask(asking('GET', '/broken'))).statusCode, 500);
  });

  /// An event stream at [path], whose cancelling completes the future.
  ({StreamController<List<int>> events, Future<void> cancelled}) eventsAt(
    String path,
  ) {
    final cancelled = Completer<void>();
    final events = StreamController<List<int>>(onCancel: cancelled.complete);
    answers[path] = (_) => Response.ok(
      events.stream,
      headers: {'content-type': 'text/event-stream'},
    );
    return (events: events, cancelled: cancelled.future);
  }

  test('events arrive one by one while the stream is open', () async {
    final stream = eventsAt('/events');
    final http.StreamedResponse answer = await caller.send(
      asking('GET', '/events'),
    );
    expect(answer.headers['content-type'], 'text/event-stream');
    final received = StreamIterator(answer.stream.transform(utf8.decoder));

    for (final event in ['data: 1\n\n', 'data: 2\n\n']) {
      stream.events.add(utf8.encode(event));
      expect(await received.moveNext(), isTrue);
      expect(received.current, event);
    }
    await stream.events.close();
    expect(await received.moveNext(), isFalse);
  });

  test(
    'a caller that leaves a quiet stream ends the daemon\'s work on it',
    () async {
      final stream = eventsAt('/events');
      final leaving = http.Client();
      await leaving.send(asking('GET', '/events'));

      leaving.close();

      await stream.cancelled.timeout(const Duration(seconds: 15));
    },
  );

  test('a caller that leaves before the answer ends what it streams', () async {
    final stream = eventsAt('/events');
    final asked = Completer<void>();
    final mayAnswer = Completer<void>();
    final answerEvents = answers['/events']!;
    answers['/events'] = (request) async {
      asked.complete();
      await mayAnswer.future;
      return answerEvents(request);
    };
    final leaving = http.Client();
    final Future<http.StreamedResponse> unanswered = leaving.send(
      asking('GET', '/events'),
    );
    unawaited(unanswered.then((_) {}, onError: (_) {}));
    await asked.future;

    leaving.close();
    mayAnswer.complete();

    await stream.cancelled.timeout(const Duration(seconds: 15));
  });

  /// Asks over a socket that takes the head of the answer and no more.
  Future<Socket> askWithoutReading(String path) async {
    final Uri url = Uri.parse(service.url);
    final socket = await Socket.connect(url.host, url.port);
    addTearDown(socket.destroy);
    socket.write(
      'GET /mac$path HTTP/1.1\r\nhost: a\r\n'
      'authorization: Bearer ${FeedbackServiceProcess.password}\r\n'
      '${MacLinkHttp.daemonPasswordHeader}: $daemonPassword\r\n\r\n',
    );
    final answered = Completer<void>();
    late final StreamSubscription<List<int>> reading;
    reading = socket.listen((_) {
      reading.pause();
      if (!answered.isCompleted) answered.complete();
    }, onError: (_) {});
    await answered.future;
    return socket;
  }

  test(
    'a body nobody reads is not read ahead, and holds up no other',
    () async {
      const chunkBytes = 64 * 1024;
      const mostChunks = 4096;
      var chunksMade = 0;
      answers['/large'] = (_) => Response.ok(() async* {
        for (; chunksMade < mostChunks; chunksMade++) {
          yield Uint8List(chunkBytes);
        }
      }());
      answers['/small'] = (_) => Response.ok('here');
      await askWithoutReading('/large');

      for (var asked = 0; asked < 20; asked++) {
        expect((await ask(asking('GET', '/small'))).body, 'here');
      }
      // The system's own socket buffers take some of it, a few MB at most.
      expect(chunksMade, lessThan(mostChunks ~/ 4));
    },
  );

  test('a reader too far behind on events is cut off', () async {
    final stream = eventsAt('/events');
    final Future<Socket> reader = askWithoutReading('/events');
    var isCancelled = false;
    unawaited(stream.cancelled.then((_) => isCancelled = true));
    final event = Uint8List(1024 * 1024);
    for (var sent = 0; sent < 64 && !isCancelled; sent++) {
      stream.events.add(event);
      // Lets the event go out as far as it can.
      await ask(asking('GET', '/none'));
    }
    await reader;

    expect(isCancelled, isTrue);
  });

  test('the feedback password alone commands nothing', () async {
    var isReached = false;
    answers['/deploy'] = (_) {
      isReached = true;
      return Response.ok('');
    };

    for (final password in [null, 'wrong']) {
      final http.Response answer = await ask(
        asking('POST', '/deploy', password: password),
      );
      expect(answer.statusCode, 401, reason: '$password');
    }
    final http.Response outsider = await ask(
      asking('POST', '/deploy', feedbackPassword: 'wrong'),
    );
    expect(outsider.statusCode, 401);
    expect(isReached, isFalse);
  });

  Future<WebSocket> connectAsMac({String knows = daemonPassword}) =>
      WebSocket.connect(
        '${service.url.replaceFirst('http', 'ws')}/mac-link',
        headers: {
          'Authorization': 'Bearer ${FeedbackServiceProcess.password}',
          MacLinkHttp.daemonPasswordProofHeader: MacLinkHttp.proofOf(knows),
        },
      );

  test(
    'a link that does not know the daemon password is not told it',
    () async {
      await macLink.stop();
      final WebSocket impostor = await connectAsMac(knows: 'a guess');
      final received = <MacLinkFrameKind?>[];
      impostor.listen(
        (message) => received.add(MacLinkFrame.decode(message)?.kind),
      );

      expect((await ask(asking('GET', '/projects'))).statusCode, 401);
      expect(received, isNot(contains(MacLinkFrameKind.request)));
      await impostor.close();
    },
  );

  test('without a Mac it says so at once, and since when', () async {
    await macLink.stop();
    await until(
      () async => (await linkStatus())['isConnected'] == false,
      what: 'the Mac is away',
    );
    final Object? lastSeenAt = (await linkStatus())['lastSeenAt'];
    expect(lastSeenAt, isNotNull);

    final http.Response refusal = await ask(asking('POST', '/deploy'));
    expect((refusal.statusCode, reasonOf(refusal)), (503, 'macAway'));
    expect(jsonDecode(refusal.body), containsPair('lastSeenAt', lastSeenAt));

    await service.restart();
    expect((await linkStatus())['lastSeenAt'], lastSeenAt);
  });

  test('a daemon that restarts is told apart from a Mac away', () async {
    macLink.announceRestart();
    await until(
      () async => (await linkStatus())['isRestarting'] == true,
      what: 'the restart is known',
    );
    await macLink.stop();

    final http.Response refusal = await ask(asking('GET', '/projects'));
    expect((refusal.statusCode, reasonOf(refusal)), (503, 'daemonRestarting'));

    service.setClockAhead(const Duration(minutes: 3));
    expect(reasonOf(await ask(asking('GET', '/projects'))), 'macAway');
  });

  test(
    'a command cut off midway has an unknown outcome, a read does not',
    () async {
      final asked = [Completer<void>(), Completer<void>()];
      final never = Completer<Response>();
      answers['/commit'] = (_) {
        asked[0].complete();
        return never.future;
      };
      answers['/projects'] = (_) {
        asked[1].complete();
        return never.future;
      };
      final Future<http.Response> command = ask(asking('POST', '/commit'));
      final Future<http.Response> read = ask(asking('GET', '/projects'));
      await Future.wait([for (final each in asked) each.future]);

      await macLink.stop();

      expect((await command).statusCode, 502);
      expect(reasonOf(await command), 'outcomeUnknown');
      expect(reasonOf(await read), 'macAway');
    },
  );

  test('an answer cut off midway does not read as whole', () async {
    final stream = eventsAt('/events');
    final http.StreamedResponse answer = await caller.send(
      asking('GET', '/events'),
    );
    stream.events.add(utf8.encode('data: 1\n\n'));
    final Future<void> rest = answer.stream.drain<void>();
    final Future<void> isCut = expectLater(
      rest,
      throwsA(isA<http.ClientException>()),
    );

    await macLink.stop();

    await isCut;
    await stream.cancelled;
  });

  test('the link comes back by itself after the service restarts', () async {
    answers['/projects'] = (_) => Response.ok('here');

    await service.restart();
    await untilConnected();

    expect((await ask(asking('GET', '/projects'))).body, 'here');
  });

  test('a newer connection takes the place of the older', () async {
    final WebSocket newer = await connectAsMac();
    final requested = Completer<MacLinkFrame>();
    newer.listen((message) {
      final MacLinkFrame? frame = MacLinkFrame.decode(message);
      if (frame?.kind == MacLinkFrameKind.request && !requested.isCompleted) {
        requested.complete(frame);
      }
    });
    // Keeps the older from taking it back, as the daemon it was would be gone.
    await macLink.stop();
    expect((await linkStatus())['isConnected'], isTrue);

    final Future<http.Response> answer = ask(asking('GET', '/projects'));
    expect((await requested.future).json['path'], '/projects');
    await newer.close();
    expect(reasonOf(await answer), 'macAway');
  });

  test('what cannot be read ends the link, not the service', () async {
    await macLink.stop();
    final WebSocket broken = await connectAsMac();
    final ended = Completer<void>();
    broken.listen((message) {
      final MacLinkFrame? frame = MacLinkFrame.decode(message);
      if (frame?.kind != MacLinkFrameKind.request) return;
      broken.add(
        MacLinkFrame(
          MacLinkFrameKind.response,
          streamId: frame!.streamId,
          payload: utf8.encode('not JSON'),
        ).encode(),
      );
    }, onDone: ended.complete);

    expect(reasonOf(await ask(asking('GET', '/projects'))), 'macAway');
    await ended.future;
    expect((await linkStatus())['isConnected'], isFalse);
  });

  group('silence', () {
    const pulse = MacLinkPulse(
      beatEvery: Duration(milliseconds: 50),
      // Longer than a busy Mac holds up this test, which would read as silence.
      goneAfter: Duration(seconds: 1),
    );

    test('a Mac that goes silent is away, its requests included', () async {
      final quickService = await FeedbackServiceProcess.start(
        macLinkPulse: pulse,
      );
      addTearDown(quickService.stop);
      final Uri url = Uri.parse(quickService.url);
      // A Mac asleep: its connection is open and nothing reads it.
      final socket = await Socket.connect(url.host, url.port);
      addTearDown(socket.destroy);
      final upgraded = Completer<void>();
      late final StreamSubscription<List<int>> reading;
      reading = socket.listen((_) {
        reading.pause();
        if (!upgraded.isCompleted) upgraded.complete();
      }, onError: (_) {});
      socket.write(
        'GET /mac-link HTTP/1.1\r\nhost: a\r\nconnection: Upgrade\r\n'
        'upgrade: websocket\r\nsec-websocket-version: 13\r\n'
        'sec-websocket-key: AAAAAAAAAAAAAAAAAAAAAA==\r\n'
        'authorization: Bearer ${FeedbackServiceProcess.password}\r\n'
        '${MacLinkHttp.daemonPasswordProofHeader}: '
        '${MacLinkHttp.proofOf(daemonPassword)}\r\n\r\n',
      );
      await upgraded.future;

      final request =
          http.Request('GET', Uri.parse('${quickService.url}/mac/projects'))
            ..headers.addAll({
              'Authorization': 'Bearer ${FeedbackServiceProcess.password}',
              MacLinkHttp.daemonPasswordHeader: daemonPassword,
            });
      final http.Response refusal = await ask(request);

      expect((refusal.statusCode, reasonOf(refusal)), (503, 'macAway'));
    });

    test('requests caught by a sleeping Mac fail within about 10 seconds', () {
      const shipped = MacLinkPulse();
      expect(
        shipped.goneAfter + shipped.beatEvery,
        lessThanOrEqualTo(const Duration(seconds: 10)),
      );
    });

    test('an answer slower than that is waited for', () async {
      final quickService = await FeedbackServiceProcess.start(
        macLinkPulse: pulse,
      );
      addTearDown(quickService.stop);
      final quickLink = MacLink(
        serviceUrls: [quickService.url],
        feedbackPassword: FeedbackServiceProcess.password,
        daemonPassword: daemonPassword,
        pulse: pulse,
        handler: (_) async {
          await Future<void>.delayed(pulse.goneAfter * 2);
          return Response.ok('handed over');
        },
      )..start();
      addTearDown(quickLink.stop);
      await until(
        () async =>
            (await quickService.served('/mac-link'))['isConnected'] == true,
        what: 'the Mac is connected',
      );
      final request =
          http.Request('POST', Uri.parse('${quickService.url}/mac/hand-over'))
            ..headers.addAll({
              'Authorization': 'Bearer ${FeedbackServiceProcess.password}',
              MacLinkHttp.daemonPasswordHeader: daemonPassword,
            });

      expect((await ask(request)).body, 'handed over');
    });
  });

  group('an outage', () {
    /// The outage of a link that has tried in vain, [after] it began.
    Future<String?> reasonAfter(
      Duration after, {
      String? url,
      String feedbackPassword = FeedbackServiceProcess.password,
    }) async {
      var time = DateTime(2027, 1, 1, 9);
      return withClock(Clock(() => time), () async {
        final dials = _DialCount();
        final link = MacLink(
          serviceUrls: [url ?? 'http://127.0.0.1:1'],
          feedbackPassword: feedbackPassword,
          daemonPassword: daemonPassword,
          firstRedialAfter: const Duration(milliseconds: 1),
          handler: (_) => Response.ok(''),
          listNetworkInterfaces: () async => const [],
        );
        HttpOverrides.runWithHttpOverrides(link.start, dials);
        addTearDown(link.stop);
        // A minute at a time, each once the link has dialed in the last: a
        // longer gap between two dials reads as the Mac having slept.
        final DateTime end = time.add(after);
        while (time.isBefore(end)) {
          time = time.add(const Duration(minutes: 1));
          final int dialsBefore = dials.count;
          await until(() => dials.count > dialsBefore, what: 'it dials again');
        }
        return link.outage?.reason;
      });
    }

    test('is told after 5 minutes, with why', () async {
      expect(await reasonAfter(const Duration(minutes: 4)), isNull);
      expect(
        await reasonAfter(const Duration(minutes: 5)),
        'This Mac is not on a network.',
      );
    });

    test('names a refused password', () async {
      expect(
        await reasonAfter(
          const Duration(minutes: 6),
          url: service.url,
          feedbackPassword: 'old password',
        ),
        'The home server refused the feedback password.',
      );
    });

    test('there is none while the link is up', () {
      withClock(
        Clock.fixed(DateTime.now().add(const Duration(hours: 1))),
        () => expect(macLink.outage, isNull),
      );
    });
  });
}

/// Counts the attempts of a link started under it: each makes one client for
/// its only address.
class _DialCount() extends HttpOverrides {
  int count = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    count++;
    return super.createHttpClient(context);
  }
}
