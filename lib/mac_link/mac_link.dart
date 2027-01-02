import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:ethan_utils/headless.dart';
import 'package:shelf/shelf.dart';

import '../server/request_route.dart';
import 'mac_link_frame.dart';
import 'mac_link_outage.dart';
import 'mac_link_outlet.dart';
import 'mac_link_socket.dart';

const _log = ELogger('MacLink');

/// The daemon's end of the Mac link: a connection out to the home server, kept
/// up for as long as the daemon serves, on which it answers what callers ask of
/// it there. Nothing that goes wrong here reaches the rest of the daemon.
class MacLink({
  /// Most preferred first, such as `http://host:3005`.
  required final List<String> serviceUrls,
  required final String feedbackPassword,
  required final String daemonPassword,

  /// What the daemon's own port answers with.
  required final Handler handler,
  final MacLinkPulse pulse = const MacLinkPulse(),
  final Duration firstRedialAfter = const Duration(seconds: 1),
  final Future<List<NetworkInterface>> Function() listNetworkInterfaces =
      NetworkInterface.list,
}) {
  static const _slowestRedial = Duration(seconds: 30);
  static const _dialTimeout = Duration(seconds: 4);

  /// A link that lasted less is not a sign that the next will hold.
  static const _steadyAfter = Duration(seconds: 30);
  static const _outageAfter = Duration(minutes: 5);

  /// Attempts are never this far apart while the Mac is awake.
  static const _sleptBetweenAttempts = Duration(minutes: 2);

  bool _isStopped = false;
  MacLinkSocket? _socket;
  Completer<void>? _redialWait;
  DateTime? _downSince;
  DateTime _lastAttemptAt = clock.now();
  String _whyDown = '';

  /// Null while the link is up, and for the first minutes it is not.
  MacLinkOutage? get outage {
    final DateTime? since = _downSince;
    final DateTime now = clock.now();
    if (since == null ||
        now.difference(since) < _outageAfter ||
        // Just awake, and about to dial.
        now.difference(_lastAttemptAt) > _sleptBetweenAttempts) {
      return null;
    }
    return MacLinkOutage(since: since, reason: _whyDown);
  }

  /// Once. A stopped link stays stopped.
  void start() {
    _downSince = clock.now();
    // As shelf serves the daemon's port: an error a handler leaves behind is
    // logged, where it would otherwise end the daemon and the deploy it runs.
    runZonedGuarded(
      () => unawaited(_stayConnected()),
      (error, stackTrace) => _log.warn('Mac link', error, stackTrace),
    );
  }

  Future<void> stop() async {
    _isStopped = true;
    _redialWait?.complete();
    _redialWait = null;
    await _socket?.close();
  }

  /// So that callers hear of a restart and not of a Mac that is away.
  void announceRestart() =>
      _socket?.send(const MacLinkFrame(MacLinkFrameKind.restarting));

  Future<void> _stayConnected() async {
    Duration redialAfter = firstRedialAfter;
    while (!_isStopped) {
      final DateTime attemptAt = clock.now();
      if (_downSince != null &&
          attemptAt.difference(_lastAttemptAt) > _sleptBetweenAttempts) {
        _downSince = attemptAt;
      }
      _lastAttemptAt = attemptAt;
      try {
        final WebSocket? webSocket = await _dial();
        if (webSocket != null) {
          final DateTime connectedAt = clock.now();
          await _serve(webSocket);
          if (clock.now().difference(connectedAt) >= _steadyAfter) {
            redialAfter = firstRedialAfter;
          }
          _lastAttemptAt = clock.now();
        }
      } on Object catch (error, stackTrace) {
        _whyDown = 'The link to the home server failed: $error';
        _log.warn('Mac link failed', error, stackTrace);
      }
      if (_isStopped) return;
      final wait = _redialWait = Completer<void>();
      final timer = Timer(redialAfter, () {
        if (!wait.isCompleted) wait.complete();
      });
      await wait.future;
      timer.cancel();
      _redialWait = null;
      redialAfter = Duration(
        microseconds: min(
          redialAfter.inMicroseconds * 2,
          _slowestRedial.inMicroseconds,
        ),
      );
    }
  }

  /// The first address that takes the link; null, with [_whyDown] set, when
  /// none does.
  Future<WebSocket?> _dial() async {
    String? refusal;
    for (final url in serviceUrls) {
      final dialer = HttpClient()..connectionTimeout = _dialTimeout;
      try {
        return await WebSocket.connect(
          '${url.replaceFirst('http', 'ws')}${MacLinkHttp.linkPath}',
          headers: {
            HttpHeaders.authorizationHeader: 'Bearer $feedbackPassword',
            MacLinkHttp.daemonPasswordProofHeader: MacLinkHttp.proofOf(
              daemonPassword,
            ),
          },
          compression: CompressionOptions.compressionOff,
          customClient: dialer,
        ).timeout(_dialTimeout);
      } on WebSocketException catch (error) {
        dialer.close(force: true);
        refusal = error.httpStatusCode == HttpStatus.unauthorized
            ? 'The home server refused the feedback password.'
            : 'The home server answered but did not take the link: '
                  '${error.message}';
      } on Exception {
        // Also ends an attempt that timed out, which could connect later.
        dialer.close(force: true);
      }
    }
    final String whyDown = refusal ?? await _whyNoAddressAnswers();
    if (whyDown != _whyDown) _log.warn('Mac link is down: $whyDown');
    _whyDown = whyDown;
    return null;
  }

  Future<String> _whyNoAddressAnswers() async {
    final List<NetworkInterface> interfaces = [
      for (final interface in await listNetworkInterfaces())
        if (interface.addresses.any((address) => !address.isLoopback))
          interface,
    ];
    if (interfaces.isEmpty) return 'This Mac is not on a network.';
    final bool isTailscaleOn = interfaces.any(
      (interface) => interface.addresses.any(_isTailscaleAddress),
    );
    return isTailscaleOn
        ? 'The home server does not answer, at home or over Tailscale.'
        : 'The home server does not answer, and Tailscale is off on this Mac. '
              'Away from home, turn it on.';
  }

  /// Tailscale gives each device an address in 100.64.0.0/10.
  static bool _isTailscaleAddress(InternetAddress address) =>
      address.type == InternetAddressType.IPv4 &&
      address.rawAddress[0] == 100 &&
      address.rawAddress[1] >= 64 &&
      address.rawAddress[1] < 128;

  /// Completes once the link is down again.
  Future<void> _serve(WebSocket webSocket) async {
    final closed = Completer<void>();
    final Map<int, _AnswerUnderWay> underWay = {};
    late final MacLinkSocket socket;
    socket = MacLinkSocket(
      webSocket: webSocket,
      pulse: pulse,
      log: _log.warn,
      onFrame: (frame) {
        if (frame.kind != MacLinkFrameKind.request) {
          underWay[frame.streamId]?.take(frame);
          return;
        }
        final answer = _AnswerUnderWay(
          streamId: frame.streamId,
          send: socket.send,
          onOver: () => underWay.remove(frame.streamId),
        );
        underWay[frame.streamId] = answer;
        unawaited(answer.give(frame, handler));
      },
      onClosed: () {
        for (final answer in [...underWay.values]) {
          answer.abandon();
        }
        closed.complete();
      },
    );
    _socket = socket;
    _downSince = null;
    _log.log('Mac link is up');
    // Stopped while dialing.
    if (_isStopped) await socket.close();
    await closed.future;
    _socket = null;
    _downSince = clock.now();
    _whyDown = 'The connection to the home server was lost.';
    if (!_isStopped) _log.warn('Mac link was lost');
  }
}

/// The daemon's answer to one request, until it is sent whole or nobody wants
/// it.
class _AnswerUnderWay({
  required final int streamId,
  required final void Function(MacLinkFrame frame) send,
  required final void Function() onOver,
}) {
  /// Events wait in memory when their reader is slow. One this far behind is cut
  /// off, and starts from the present when it connects again.
  static const _mostEventBytesWaiting = 4 * 1024 * 1024;

  late final _outlet = MacLinkOutlet(streamId: streamId, send: send);
  final _requestBody = StreamController<List<int>>();
  StreamSubscription<List<int>>? _answerBody;
  bool _isOver = false;

  void take(MacLinkFrame frame) {
    switch (frame.kind) {
      case MacLinkFrameKind.chunk:
        _requestBody.add(frame.payload);
      case MacLinkFrameKind.end:
        unawaited(_requestBody.close());
      case MacLinkFrameKind.credit:
        _outlet.grant(frame.creditedBytes);
      case MacLinkFrameKind.cancel:
        abandon();
      default:
        break;
    }
  }

  Future<void> give(MacLinkFrame request, Handler handler) async {
    Response answer;
    try {
      answer = await handler(_read(request));
    } on Object catch (error, stackTrace) {
      _log.warn('A relayed request failed', error, stackTrace);
      answer = Response.internalServerError(
        body: jsonEncode({'error': 'Workbench failed to answer'}),
        headers: const {'Content-Type': 'application/json'},
      );
    }
    if (_isOver) {
      // Lets go of what the answer would have streamed.
      unawaited(answer.read().listen((_) {}).cancel());
      return;
    }
    send(
      MacLinkFrame.json(
        MacLinkFrameKind.response,
        streamId: streamId,
        body: {
          'status': answer.statusCode,
          'headers': MacLinkHeaders.forwarded(answer.headersAll),
        },
      ),
    );
    final bool isEventStream =
        answer.headers['content-type']?.startsWith('text/event-stream') ??
        false;
    isEventStream ? _sendEvents(answer.read()) : _sendBody(answer.read());
  }

  Request _read(MacLinkFrame frame) {
    final Map<String, dynamic> request = frame.json;
    return Request(
      request['method'] as String,
      Uri.parse('http://workbench${request['path']}'),
      headers: MacLinkHeaders.fromJson(request['headers']),
      context: RequestRoute.relayedContext,
      body: _requestBody.stream.map((chunk) {
        // Runs as the handler takes it, so that one that does not read its
        // request is sent no more than a window of it.
        if (!_isOver) {
          send(MacLinkFrame.credit(streamId: streamId, bytes: chunk.length));
        }
        return chunk;
      }),
    );
  }

  void _sendBody(Stream<List<int>> body) {
    _answerBody = body.listen(
      // Nothing more is read until this has gone out.
      (bytes) => _answerBody!.pause(_outlet.sendAll(bytes)),
      onDone: _end,
      onError: _fail,
      cancelOnError: true,
    );
  }

  /// Never paused, since what sends events would then queue them without limit.
  void _sendEvents(Stream<List<int>> events) {
    var bytesWaiting = 0;
    Future<void> sent = Future.value();
    _answerBody = events.listen(
      (event) {
        if (bytesWaiting > _mostEventBytesWaiting) {
          _log.warn('A reader of events fell too far behind');
          _cutShort();
          return;
        }
        bytesWaiting += event.length;
        sent = sent.then((_) async {
          await _outlet.sendAll(event);
          bytesWaiting -= event.length;
        });
      },
      onDone: () => unawaited(sent.then((_) => _end())),
      onError: _fail,
      cancelOnError: true,
    );
  }

  void _fail(Object error, StackTrace stackTrace) {
    _log.warn('A relayed answer failed midway', error, stackTrace);
    _cutShort();
  }

  void _cutShort() {
    if (_isOver) return;
    send(MacLinkFrame(MacLinkFrameKind.cancel, streamId: streamId));
    abandon();
  }

  void _end() {
    if (_isOver) return;
    send(MacLinkFrame(MacLinkFrameKind.end, streamId: streamId));
    abandon();
  }

  /// Stops all work on it that can be stopped, telling nobody.
  void abandon() {
    if (_isOver) return;
    _isOver = true;
    onOver();
    _outlet.close();
    unawaited(_answerBody?.cancel());
    if (!_requestBody.isClosed) {
      // A handler still reading it must not take the part it has for the whole.
      if (_requestBody.hasListener) {
        _requestBody.addError(const HttpException('The caller went away'));
      }
      unawaited(_requestBody.close());
    }
  }
}
