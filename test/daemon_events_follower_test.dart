import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:workbench/build/build_requester.dart';
import 'package:workbench/phone/daemon_events_follower.dart';
import 'package:workbench/phone/deploy_http_client.dart';
import 'package:workbench/phone/server_request_exception.dart';

import 'support/route_through_home_server_sample.dart';

/// Apart from the tests over real sockets, which a widget test's binding would
/// replace.
void main() {
  testWidgets('an event stream that falls silent is given up, and a daemon '
      'that never gave signs of life is not', (tester) async {
    for (final (sendsSignsOfLife, isGivenUp) in [
      (true, true),
      (false, false),
    ]) {
      final events = StreamController<List<int>>();
      final network = _ClosableNetwork(events.stream);
      var isOver = false;
      final client = DeployServerClient(
        requestedBy: BuildRequester.iphoneApp,
        route: sampleRouteThroughHomeServer(),
        httpClient: network,
      );
      final StreamSubscription<void> following = client
          .watchJson('/runs/events', (json) => json, query: const {})
          .listen((_) {}, onError: (_) {}, onDone: () => isOver = true);
      await tester.pump();
      if (sendsSignsOfLife) events.add(utf8.encode(': still here\n\n'));
      events.add(utf8.encode('data: {}\n\n'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 29));
      expect(isOver, isFalse);
      await tester.pump(const Duration(seconds: 2));
      // Ending a stream takes a turn of the real event loop.
      await tester.runAsync(pumpEventQueue);
      await tester.pump();
      expect(isOver, isGivenUp);
      unawaited(following.cancel());
      await tester.pump();
    }
  });

  testWidgets('waits longer between attempts while the Mac stays away', (
    tester,
  ) async {
    var attempts = 0;
    final follower = DaemonEventsFollower<void>(
      name: 'Runs',
      open: () {
        attempts++;
        return Stream.error(
          ServerUnreachableException(cause: ServerUnreachableCause.macAway),
        );
      },
      onEvent: (_) {},
    )..start();
    for (var second = 0; second < 60; second++) {
      await tester.pump(const Duration(seconds: 1));
    }
    // At 0, 1, 3, 7 and 15 seconds, then every 10.
    expect(attempts, inInclusiveRange(8, 10));
    follower.stop();
    await tester.pump(const Duration(minutes: 1));
    expect(attempts, inInclusiveRange(8, 10));
  });
}

/// Ends its answer when closed, as a socket does.
class _ClosableNetwork(final Stream<List<int>> _answer)
    extends http.BaseClient {
  final _body = StreamController<List<int>>();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    _answer.listen((bytes) {
      if (!_body.isClosed) _body.add(bytes);
    });
    return http.StreamedResponse(_body.stream, 200);
  }

  @override
  void close() {
    if (_body.isClosed) return;
    _body.addError(http.ClientException('Connection closed'));
    unawaited(_body.close());
  }
}
