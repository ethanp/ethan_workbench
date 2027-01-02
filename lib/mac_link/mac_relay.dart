import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as path;

import 'mac_link_frame.dart';
import 'mac_link_outlet.dart';
import 'mac_link_socket.dart';

/// Why the relay itself answers instead of the Mac, as `reason` in its answer.
enum MacRelayRefusal({
  required final int status,
  required final String message,
}) {
  macAway(
    status: HttpStatus.serviceUnavailable,
    message: 'The MacBook is asleep or offline.',
  ),
  daemonRestarting(
    status: HttpStatus.serviceUnavailable,
    message: 'Workbench on the Mac is restarting.',
  ),

  /// The Mac was sent a command and then lost. It may have carried it out.
  outcomeUnknown(
    status: HttpStatus.badGateway,
    message:
        'The connection to the Mac was lost before it answered, so whether '
        'this was done is not known.',
  ),
  wrongDaemonPassword(
    status: HttpStatus.unauthorized,
    message: 'Unauthorized: check the shared password',
  ),
  tooLarge(
    status: HttpStatus.requestEntityTooLarge,
    message: 'The request is too large',
  ),
}

/// The home server's end of the Mac link: passes requests on to the daemon and
/// streams its answers back. It keeps nothing of either, and never sends a
/// request twice or later.
class MacRelay({
  /// Where it keeps when the Mac was last heard from, over a restart.
  required final String folder,
  required final void Function(String line) log,
  final DateTime Function() now = DateTime.now,
  final MacLinkPulse pulse = const MacLinkPulse(),
}) {
  /// A daemon that said it restarts and is not back by now is not coming.
  static const _restartTakesAtMost = Duration(minutes: 2);
  static const _noteLastSeenEvery = Duration(minutes: 1);
  static const _maxRequestBytes = 20 * 1024 * 1024;

  _ConnectedMac? _mac;
  DateTime? _restartingSince;
  Timer? _lastSeenNotes;
  late DateTime? _lastSeenAt = _readLastSeen();

  File get _lastSeenFile => File(path.join(folder, 'mac-last-seen.json'));

  DateTime? _readLastSeen() {
    try {
      if (!_lastSeenFile.existsSync()) return null;
      final Object? noted = jsonDecode(_lastSeenFile.readAsStringSync());
      return DateTime.tryParse('${(noted as Map)['lastSeenAt']}');
    } on Object catch (error) {
      log('When the Mac was last seen cannot be read: $error');
      return null;
    }
  }

  void _noteLastSeen(DateTime at) {
    _lastSeenAt = at;
    try {
      File('${_lastSeenFile.path}.writing')
        ..writeAsStringSync(
          jsonEncode({'lastSeenAt': at.toUtc().toIso8601String()}),
        )
        ..renameSync(_lastSeenFile.path);
    } on IOException catch (error) {
      log('When the Mac was last seen was not kept: $error');
    }
  }

  bool get _isRestarting =>
      _restartingSince != null &&
      now().difference(_restartingSince!) < _restartTakesAtMost;

  /// `{isConnected, isRestarting, lastSeenAt}`, the last null before the first
  /// connection.
  Map<String, Object?> get status => {
    'isConnected': _mac != null,
    'isRestarting': _isRestarting,
    'lastSeenAt': _lastSeenText,
  };

  String? get _lastSeenText =>
      (_mac?.socket.lastHeardAt ?? _lastSeenAt)?.toUtc().toIso8601String();

  /// Takes the daemon's connection, in place of any it had before. [request]
  /// asks for a WebSocket, and its feedback password has been checked.
  Future<void> connect(HttpRequest request) async {
    final String? proof = request.headers.value(
      MacLinkHttp.daemonPasswordProofHeader,
    );
    if (proof == null) {
      request.response.statusCode = HttpStatus.badRequest;
      await request.response.close();
      return;
    }
    final WebSocket webSocket = await WebSocketTransformer.upgrade(
      request,
      compression: CompressionOptions.compressionOff,
    );
    final _ConnectedMac? replaced = _mac;
    late final _ConnectedMac mac;
    mac = _ConnectedMac(
      webSocket: webSocket,
      daemonPasswordProof: proof,
      pulse: pulse,
      log: log,
      onRestarting: () {
        if (_mac == mac) _restartingSince = now();
      },
      onClosed: () {
        // One that was replaced says nothing about the Mac.
        if (_mac != mac) return;
        _mac = null;
        _lastSeenNotes?.cancel();
        _noteLastSeen(mac.socket.lastHeardAt);
        log('The Mac is no longer connected');
      },
    );
    _mac = mac;
    _restartingSince = null;
    _noteLastSeen(now());
    _lastSeenNotes?.cancel();
    _lastSeenNotes = Timer.periodic(
      _noteLastSeenEvery,
      (_) => _noteLastSeen(mac.socket.lastHeardAt),
    );
    log('The Mac is connected');
    await replaced?.socket.close();
  }

  /// Has the Mac answer [request], whose feedback password the caller has
  /// checked. Every failure is answered here.
  Future<void> relay(HttpRequest request) async {
    final _ConnectedMac? mac = _mac;
    if (mac == null || _isRestarting) return _refuse(request, _whyAway);
    final String? daemonPassword = request.headers.value(
      MacLinkHttp.daemonPasswordHeader,
    );
    if (daemonPassword != null &&
        MacLinkHttp.proofOf(daemonPassword) != mac.daemonPasswordProof) {
      return _refuse(request, MacRelayRefusal.wrongDaemonPassword);
    }
    if (request.contentLength > _maxRequestBytes) {
      return _refuse(request, MacRelayRefusal.tooLarge);
    }

    final _RelayedRequest relayed = mac.open({
      'method': request.method,
      // Without the `/mac` in front.
      'path': request.uri.hasQuery
          ? '${request.uri.path.substring(4)}?${request.uri.query}'
          : request.uri.path.substring(4),
      'headers': _headersForDaemon(request, daemonPassword),
    });
    final Socket caller;
    try {
      var received = 0;
      await for (final chunk in request) {
        received += chunk.length;
        if (received > _maxRequestBytes) {
          relayed.cancel();
          await _refuse(request, MacRelayRefusal.tooLarge);
          return;
        }
        // Does nothing once the daemon has answered without reading it all.
        await relayed.outlet.sendAll(chunk);
      }
      relayed.endBody();
      // dart:io notices that a caller has gone only when it next writes to it,
      // and an event stream can be quiet for hours. Its socket says so at once.
      caller = await request.response.detachSocket(writeHeaders: false);
    } on Exception {
      // The caller went away while sending.
      relayed.cancel();
      return;
    }
    await _passOn(
      relayed,
      _Caller(caller, onGone: relayed.cancel),
      method: request.method,
    );
  }

  static Map<String, List<String>> _headersForDaemon(
    HttpRequest request,
    String? daemonPassword,
  ) {
    final Map<String, List<String>> received = {};
    request.headers.forEach((name, values) => received[name] = values);
    received
      // The feedback password, which is not the daemon's to see.
      ..remove(HttpHeaders.authorizationHeader)
      ..remove(MacLinkHttp.daemonPasswordHeader);
    return {
      ...MacLinkHeaders.forwarded(received),
      if (daemonPassword != null)
        HttpHeaders.authorizationHeader: ['Bearer $daemonPassword'],
    };
  }

  Future<void> _passOn(
    _RelayedRequest relayed,
    _Caller caller, {
    required String method,
  }) async {
    try {
      final _AnswerHead? head = await relayed.head;
      if (head == null) {
        final bool isCommand = method != 'GET' && method != 'HEAD';
        await caller.answer(
          isCommand ? MacRelayRefusal.outcomeUnknown : _whyAway,
          _refusalBody,
        );
        return;
      }
      caller.begin(head, isHead: method == 'HEAD');
      await for (final chunk in relayed.body) {
        await caller.write(chunk);
        relayed.grant(chunk.length);
      }
      await caller.end();
    } on Object {
      // Cut short, by the caller or the Mac. Closing without the end of the
      // body is how a caller still there learns that there was more.
      relayed.cancel();
      caller.cut();
    }
  }

  MacRelayRefusal get _whyAway => _isRestarting
      ? MacRelayRefusal.daemonRestarting
      : MacRelayRefusal.macAway;

  String _refusalBody(MacRelayRefusal refusal) => jsonEncode({
    'error': refusal.message,
    'reason': refusal.name,
    'lastSeenAt': _lastSeenText,
  });

  Future<void> _refuse(HttpRequest request, MacRelayRefusal refusal) async {
    final HttpResponse response = request.response
      ..statusCode = refusal.status
      // The body may be unread, so the connection cannot be used again.
      ..persistentConnection = false
      ..headers.contentType = ContentType.json
      ..write(_refusalBody(refusal));
    try {
      await response.close();
    } on IOException {
      // The caller has gone.
    }
  }

  Future<void> close() async {
    await _mac?.socket.close();
  }
}

/// The daemon's connection and the requests under way on it.
class _ConnectedMac({
  required WebSocket webSocket,
  required final String daemonPasswordProof,
  required MacLinkPulse pulse,
  required void Function(String line) log,
  required final void Function() onRestarting,
  required void Function() onClosed,
}) {
  this {
    socket = MacLinkSocket(
      webSocket: webSocket,
      pulse: pulse,
      log: log,
      onFrame: _take,
      onClosed: () {
        onClosed();
        for (final relayed in [..._underWay.values]) {
          relayed._lose();
        }
        _underWay.clear();
      },
    );
  }

  late final MacLinkSocket socket;
  final Map<int, _RelayedRequest> _underWay = {};
  int _lastStreamId = 0;

  _RelayedRequest open(Map<String, Object?> request) {
    final int streamId = ++_lastStreamId;
    final relayed = _RelayedRequest(
      streamId: streamId,
      send: socket.send,
      onOver: () => _underWay.remove(streamId),
    );
    _underWay[streamId] = relayed;
    socket.send(
      MacLinkFrame.json(
        MacLinkFrameKind.request,
        streamId: streamId,
        body: request,
      ),
    );
    return relayed;
  }

  void _take(MacLinkFrame frame) {
    if (frame.kind == MacLinkFrameKind.restarting) onRestarting();
    // None for a request the caller has given up on meanwhile.
    _underWay[frame.streamId]?._take(frame);
  }
}

class const _AnswerHead({
  required final int status,
  required final Map<String, List<String>> headers,
});

/// One request the Mac has been sent, until its answer is whole.
class _RelayedRequest({
  required final int streamId,
  required final void Function(MacLinkFrame frame) send,
  required final void Function() onOver,
}) {
  late final outlet = MacLinkOutlet(streamId: streamId, send: send);
  final _head = Completer<_AnswerHead?>();
  final _body = StreamController<List<int>>();
  bool _isOver = false;

  /// Null when the Mac was lost first.
  Future<_AnswerHead?> get head => _head.future;

  /// Ends with an error when the rest of it was lost. At most a window of it
  /// waits here to be read: the daemon sends more on [grant].
  Stream<List<int>> get body => _body.stream;

  void grant(int bytes) {
    if (!_isOver) send(MacLinkFrame.credit(streamId: streamId, bytes: bytes));
  }

  void endBody() {
    if (!_isOver) send(MacLinkFrame(MacLinkFrameKind.end, streamId: streamId));
  }

  /// Tells the daemon that nobody waits for the answer. Harmless once over.
  void cancel() {
    if (_isOver) return;
    send(MacLinkFrame(MacLinkFrameKind.cancel, streamId: streamId));
    _lose();
  }

  void _take(MacLinkFrame frame) {
    switch (frame.kind) {
      case MacLinkFrameKind.response when !_head.isCompleted:
        final Map<String, dynamic> head = frame.json;
        _head.complete(
          _AnswerHead(
            status: head['status'] as int,
            headers: MacLinkHeaders.fromJson(head['headers']),
          ),
        );
      case MacLinkFrameKind.chunk:
        _body.add(frame.payload);
      case MacLinkFrameKind.credit:
        outlet.grant(frame.creditedBytes);
      case MacLinkFrameKind.end:
        _finish();
      case MacLinkFrameKind.cancel:
        _lose();
      default:
        break;
    }
  }

  void _lose() {
    if (_isOver) return;
    if (_head.isCompleted) {
      _body.addError(const HttpException('The Mac stopped answering'));
    } else {
      _head.complete(null);
    }
    _finish();
  }

  void _finish() {
    if (_isOver) return;
    _isOver = true;
    onOver();
    outlet.close();
    unawaited(_body.close());
  }
}

/// Whoever asked, over the socket their request came on.
class _Caller(final Socket _socket, {required final void Function() onGone}) {
  this {
    _socket.listen(
      (_) {},
      onDone: onGone,
      onError: (Object _) => onGone(),
      cancelOnError: true,
    );
    // A failed write is thrown by [write] as well.
    _socket.done.ignore();
  }

  static const _endOfChunkedBody = '0\r\n\r\n';
  bool _isChunked = false;
  bool _hasBody = true;

  void begin(_AnswerHead head, {required bool isHead}) {
    _hasBody =
        !isHead &&
        head.status != HttpStatus.noContent &&
        head.status != HttpStatus.notModified;
    // Either the length or the chunks tell the caller whether it got it all.
    _isChunked =
        _hasBody &&
        !head.headers.keys.any(
          (name) => name.toLowerCase() == HttpHeaders.contentLengthHeader,
        );
    final written = StringBuffer('HTTP/1.1 ${head.status} \r\n');
    for (final MapEntry(key: name, value: values) in MacLinkHeaders.forwarded(
      head.headers,
    ).entries) {
      for (final value in values) {
        written.write('$name: ${value.replaceAll(RegExp(r'[\r\n]'), ' ')}\r\n');
      }
    }
    if (_isChunked) written.write('transfer-encoding: chunked\r\n');
    written.write('connection: close\r\n\r\n');
    _socket.add(utf8.encode(written.toString()));
  }

  /// Completes once the system has taken [chunk], which it does as fast as the
  /// caller reads.
  Future<void> write(List<int> chunk) async {
    if (!_hasBody || chunk.isEmpty) return;
    if (_isChunked) _socket.write('${chunk.length.toRadixString(16)}\r\n');
    _socket.add(chunk);
    if (_isChunked) _socket.write('\r\n');
    await _socket.flush();
  }

  Future<void> end() async {
    if (_isChunked) _socket.write(_endOfChunkedBody);
    await _socket.flush();
    await _socket.close();
    _socket.destroy();
  }

  Future<void> answer(
    MacRelayRefusal refusal,
    String Function(MacRelayRefusal refusal) bodyOf,
  ) async {
    final Uint8List body = utf8.encode(bodyOf(refusal));
    begin(
      _AnswerHead(
        status: refusal.status,
        headers: {
          HttpHeaders.contentTypeHeader: ['application/json'],
          HttpHeaders.contentLengthHeader: ['${body.length}'],
        },
      ),
      isHead: false,
    );
    await write(body);
    await end();
  }

  void cut() => _socket.destroy();
}
