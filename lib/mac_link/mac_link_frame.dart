/// What the daemon and the home server send each other over the Mac link. Plain
/// Dart, as both ends are compiled without Flutter.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// The HTTP names both ends and the callers of the relay share.
abstract final class MacLinkHttp() {
  static const linkPath = '/mac-link';

  /// A caller's request to the Mac is this and the daemon's own path.
  static const relayedPathStart = '/mac/';

  /// The daemon's own password, which the relay hands to the daemon as its
  /// `Authorization`.
  static const daemonPasswordHeader = 'x-workbench-password';

  /// What the daemon sends as it connects: see [proofOf].
  static const daemonPasswordProofHeader = 'x-workbench-password-proof';

  /// Shows the relay that the connecting process knows the daemon's password.
  /// Every synced app has the feedback password, which is enough to connect, so
  /// the relay passes a caller's daemon password on only to a link that already
  /// knew it.
  static String proofOf(String daemonPassword) =>
      '${sha256.convert(utf8.encode('mac-link:$daemonPassword'))}';
}

/// The two ends can be of different versions for a while, so a kind keeps its
/// place: add new ones at the end.
enum MacLinkFrameKind() {
  /// To the daemon: `{method, path, headers: {name: [value]}}`. Its body
  /// follows as [chunk]s and an [end].
  request,

  /// From the daemon: `{status, headers: {name: [value]}}`, then as above.
  response,
  chunk,
  end,

  /// Nobody wants the rest of this stream, or the rest cannot be had.
  cancel,

  /// How many more bytes of [chunk]s the other end may send on this stream.
  credit,

  /// Each end says so every few seconds, so that silence means it is gone.
  stillHere,

  /// From the daemon, which is about to exit and come back.
  restarting,
}

/// One WebSocket message: a byte for the kind, four for the stream it belongs
/// to, and the rest its payload.
class const MacLinkFrame(
  final MacLinkFrameKind kind, {

  /// The request it is about; 0 when it is about the link.
  final int streamId = 0,
  final List<int> payload = const [],
}) {
  static const _headLength = 5;

  factory json(
    MacLinkFrameKind kind, {
    required int streamId,
    required Map<String, Object?> body,
  }) => MacLinkFrame(
    kind,
    streamId: streamId,
    payload: utf8.encode(jsonEncode(body)),
  );

  factory credit({required int streamId, required int bytes}) => MacLinkFrame(
    MacLinkFrameKind.credit,
    streamId: streamId,
    payload: (ByteData(4)..setUint32(0, bytes)).buffer.asUint8List(),
  );

  /// Null for what a newer version of the other end may send.
  static MacLinkFrame? decode(Object? message) {
    if (message is! List<int> || message.length < _headLength) return null;
    final Uint8List bytes = message is Uint8List
        ? message
        : Uint8List.fromList(message);
    if (bytes[0] >= MacLinkFrameKind.values.length) return null;
    return MacLinkFrame(
      MacLinkFrameKind.values[bytes[0]],
      streamId: ByteData.sublistView(bytes).getUint32(1),
      payload: Uint8List.sublistView(bytes, _headLength),
    );
  }

  Uint8List encode() {
    final encoded = Uint8List(_headLength + payload.length);
    encoded[0] = kind.index;
    ByteData.sublistView(encoded).setUint32(1, streamId);
    encoded.setAll(_headLength, payload);
    return encoded;
  }

  Map<String, dynamic> get json =>
      jsonDecode(utf8.decode(payload)) as Map<String, dynamic>;

  int get creditedBytes =>
      ByteData.sublistView(Uint8List.fromList(payload)).getUint32(0);
}

/// Headers as both ends send them.
abstract final class MacLinkHeaders() {
  /// About one connection, not about what is sent over it.
  static const _ofOneConnection = {
    'connection',
    'keep-alive',
    'proxy-authenticate',
    'proxy-authorization',
    'te',
    'trailer',
    'transfer-encoding',
    'upgrade',
    'host',
  };

  static Map<String, List<String>> forwarded(
    Map<String, List<String>> headers,
  ) => {
    for (final MapEntry(key: name, value: values) in headers.entries)
      if (!_ofOneConnection.contains(name.toLowerCase())) name: values,
  };

  static Map<String, List<String>> fromJson(Object? headers) => {
    for (final MapEntry(key: name, value: values)
        in (headers as Map<String, dynamic>).entries)
      name: (values as List<dynamic>).cast<String>(),
  };
}
