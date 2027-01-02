import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../version_skew/version_skew_watch.dart';
import 'route_to_daemon.dart';
import 'server_request_exception.dart';

/// Without a bound the OS waits over a minute for a host that never answers.
const _connectTimeout = Duration(seconds: 6);

/// Sends requests along [route], and turns every way of getting no whole answer
/// from the daemon into a [ServerUnreachableException], both before the answer
/// starts and while its body arrives. [whyMacIsUnreachable] follows what each
/// request finds.
///
/// A request that never reached anyone is sent once more if another host
/// answers. Nothing else is ever sent again.
class DaemonHttpClient({
  required final RouteToDaemon route,

  /// Whether a daemon that is not there is probably being restarted.
  required final bool Function() isRestartExpected,
  required final ValueNotifier<ServerUnreachableException?> whyMacIsUnreachable,

  /// Set to the time of each answer of the daemon's own.
  required final ValueNotifier<DateTime?> lastAnsweredAt,
  http.Client? inner,
}) extends http.BaseClient {
  final http.Client _inner = inner ?? _newSocketClient();

  static const _neverConnected = 'Never connected';

  /// [_neverConnected], or what stands for it in dart:io's own words. Any other
  /// failure came after connecting, when the request may have been read.
  static const _neverConnectedSigns = [
    _neverConnected,
    'HTTP connection timed out',
    'Failed host lookup',
    'Connection refused',
  ];

  /// Marks what fails while connecting: afterwards, the OS can report a lost
  /// connection with the same words.
  static http.Client _newSocketClient() => IOClient(
    HttpClient()
      ..connectionTimeout = _connectTimeout
      ..connectionFactory = (url, _, _) async {
        try {
          final ConnectionTask<Socket> connecting = await Socket.startConnect(
            url.host,
            url.port,
          );
          return ConnectionTask.fromSocket(
            connecting.socket.onError<SocketException>(_throwNeverConnected),
            connecting.cancel,
          );
        } on SocketException catch (error, stackTrace) {
          _throwNeverConnected(error, stackTrace);
        }
      },
  );

  static Never _throwNeverConnected(SocketException error, StackTrace _) =>
      throw SocketException(
        '$_neverConnected: ${error.message}',
        osError: error.osError,
      );

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final bool isCommand = request.method != 'GET';
    final http.StreamedResponse answer;
    try {
      answer = await _sendToHostThatAnswers(request as http.Request);
    } on http.ClientException catch (error) {
      throw _found(_causeOf(error, isCommand: isCommand));
    }
    final Stream<List<int>> body = answer.stream.handleError(
      (Object error) => throw error is http.ClientException
          ? _found(_causeOf(error, isCommand: isCommand))
          : error,
    );
    if (answer.statusCode < HttpStatus.badRequest) {
      _heardDaemon(answer);
      return _withBody(answer, body);
    }
    final http.Response failure = await http.Response.fromStream(
      _withBody(answer, body),
    );
    final ServerUnreachableException? refusal = route.refusalIn(failure);
    if (refusal != null) throw _found(refusal);
    _heardDaemon(answer);
    return _withBody(answer, Stream.value(failure.bodyBytes));
  }

  /// Only for the daemon's own answers: the home server's refusals do not state
  /// the Mac's version.
  void _heardDaemon(http.StreamedResponse answer) {
    whyMacIsUnreachable.value = null;
    lastAnsweredAt.value = clock.now();
    VersionSkewWatch.ofThisApp.heardHeaders(AnswerWriter.mac, answer.headers);
  }

  static http.StreamedResponse _withBody(
    http.StreamedResponse answer,
    Stream<List<int>> body,
  ) => http.StreamedResponse(
    body,
    answer.statusCode,
    contentLength: answer.contentLength,
    request: answer.request,
    headers: answer.headers,
    isRedirect: answer.isRedirect,
    persistentConnection: answer.persistentConnection,
    reasonPhrase: answer.reasonPhrase,
  );

  Future<http.StreamedResponse> _sendToHostThatAnswers(
    http.Request request,
  ) async {
    try {
      return await _inner.send(_copyForCurrentHost(request));
    } on http.ClientException catch (error) {
      if (!_isNeverConnected(error) || !await route.switchToHostThatAnswers()) {
        rethrow;
      }
      return _inner.send(_copyForCurrentHost(request));
    }
  }

  /// A request can be sent only once, so each attempt has its own.
  http.Request _copyForCurrentHost(http.Request original) =>
      http.AbortableRequest(
          original.method,
          original.url.replace(host: route.baseUrl.host),
          abortTrigger: original is http.Abortable
              ? (original as http.Abortable).abortTrigger
              : null,
        )
        ..headers.addAll(original.headers)
        ..bodyBytes = original.bodyBytes;

  static bool _isNeverConnected(http.ClientException error) =>
      _neverConnectedSigns.any(error.message.contains);

  ServerUnreachableException _causeOf(
    http.ClientException error, {
    required bool isCommand,
  }) {
    final ServerUnreachableCause cause = _isNeverConnected(error)
        ? route.whenNotConnected
        : isCommand
        ? ServerUnreachableCause.outcomeUnknown
        : ServerUnreachableCause.connectionDropped;
    final bool isDaemonGone =
        cause == ServerUnreachableCause.workbenchNotRunning ||
        cause == ServerUnreachableCause.connectionDropped;
    return ServerUnreachableException(
      // Through the home server, the relay knows of a restart and says so.
      cause: isDaemonGone && route is RouteOnThisMac && isRestartExpected()
          ? ServerUnreachableCause.workbenchRestarting
          : cause,
    );
  }

  ServerUnreachableException _found(ServerUnreachableException unreachable) {
    // Polls find the same every few seconds, and each change is a new frame.
    if (unreachable.cause.showsInStrip &&
        unreachable.message != whyMacIsUnreachable.value?.message) {
      whyMacIsUnreachable.value = unreachable;
    }
    return unreachable;
  }

  @override
  void close() => _inner.close();
}
