import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:http2/http2.dart';
import 'package:path/path.dart' as path;

/// The two Apple push services. A device token works on one of them only, by
/// how the app on the phone was signed.
enum ApnsEnvironment({required final String host}) {
  sandbox(host: 'api.sandbox.push.apple.com'),
  production(host: 'api.push.apple.com'),
}

class const ApnsResponse(final int status, final String body);

/// The key Apple issued, kept as `AuthKey_<key id>.p8`.
class const ApnsKey({required final String id, required final String pem});

/// What came of pushing to one device.
class const PushOutcome({
  /// Where it was delivered; null when it was not.
  final ApnsEnvironment? deliveredTo,

  /// The token no longer reaches an installed app.
  final bool isDeviceGone = false,

  /// Why it failed, for a reason worth telling the user.
  final String? problem,
});

/// Sends through Apple's push service with a token signed by the [key].
class ApplePush({
  required final String keyFolder,
  required final DateTime Function() now,

  /// One request to Apple; replaced in tests.
  Future<ApnsResponse> Function({
    required String host,
    required String path,
    required Map<String, String> headers,
    required List<int> body,
  })?
  post,
}) {
  static const _teamId = '4VAHQKQG6P';
  static const _appBundleId = 'com.ethan.workbench';

  /// Apple refuses a token older than an hour, and one renewed too often.
  static const _tokenKept = Duration(minutes: 40);
  static final _keyFile = RegExp(r'^AuthKey_([A-Z0-9]+)\.p8$');

  final _post = post ?? _postOverHttp2;
  String? _token;
  String? _tokenKeyId;
  DateTime? _tokenSignedAt;

  /// Null while no key has been put in [keyFolder].
  Future<ApnsKey?> key() async {
    final folder = Directory(keyFolder);
    if (!await folder.exists()) return null;
    await for (final file in folder.list()) {
      final RegExpMatch? named = _keyFile.firstMatch(path.basename(file.path));
      if (named == null || file is! File) continue;
      return ApnsKey(id: named[1]!, pem: await file.readAsString());
    }
    return null;
  }

  /// Tries [knownEnvironment] first, then the other: a token sent to the wrong
  /// one is answered `BadDeviceToken`.
  Future<PushOutcome> send({
    required ApnsKey key,
    required String deviceToken,
    required ApnsEnvironment? knownEnvironment,
    required Map<String, String> headers,
    required Map<String, Object?> payload,
  }) async {
    final ApnsEnvironment first = knownEnvironment ?? ApnsEnvironment.sandbox;
    try {
      for (final environment in [
        first,
        ...ApnsEnvironment.values.where((other) => other != first),
      ]) {
        final ApnsResponse response = await _post(
          host: environment.host,
          path: '/3/device/$deviceToken',
          headers: {
            ...headers,
            'authorization': 'bearer ${_tokenFor(key)}',
            'apns-topic': _appBundleId,
          },
          body: utf8.encode(jsonEncode(payload)),
        );
        if (response.status == 200) {
          return PushOutcome(deliveredTo: environment);
        }
        if (response.status == 410) {
          return const PushOutcome(isDeviceGone: true);
        }
        if (!response.body.contains('BadDeviceToken')) {
          return PushOutcome(
            problem: 'Apple refused it: ${response.status} ${response.body}',
          );
        }
      }
      return const PushOutcome(isDeviceGone: true);
    } on JWTException catch (error) {
      return PushOutcome(problem: 'The APNs key cannot be used: $error');
    } on Exception catch (error) {
      return PushOutcome(problem: 'Apple could not be reached: $error');
    }
  }

  String _tokenFor(ApnsKey key) {
    if (_tokenKeyId == key.id &&
        now().difference(_tokenSignedAt!) < _tokenKept) {
      return _token!;
    }
    _tokenSignedAt = now();
    _tokenKeyId = key.id;
    return _token =
        JWT(
          {'iat': now().millisecondsSinceEpoch ~/ 1000},
          issuer: _teamId,
          header: {'kid': key.id},
        ).sign(
          ECPrivateKey(key.pem),
          algorithm: JWTAlgorithm.ES256,
          noIssueAt: true,
        );
  }

  static Future<ApnsResponse> _postOverHttp2({
    required String host,
    required String path,
    required Map<String, String> headers,
    required List<int> body,
  }) async {
    const timeLimit = Duration(seconds: 10);
    final SecureSocket socket = await SecureSocket.connect(
      host,
      443,
      supportedProtocols: ['h2'],
      timeout: timeLimit,
    );
    final connection = ClientTransportConnection.viaSocket(socket);
    try {
      final ClientTransportStream stream = connection.makeRequest([
        Header.ascii(':method', 'POST'),
        Header.ascii(':scheme', 'https'),
        Header.ascii(':authority', host),
        Header.ascii(':path', path),
        for (final MapEntry(:key, :value) in headers.entries)
          Header.ascii(key, value),
      ]);
      stream.sendData(body, endStream: true);
      var status = 0;
      final answer = <int>[];
      await for (final message in stream.incomingMessages.timeout(timeLimit)) {
        if (message is DataStreamMessage) answer.addAll(message.bytes);
        if (message is! HeadersStreamMessage) continue;
        for (final header in message.headers) {
          if (ascii.decode(header.name) == ':status') {
            status = int.parse(ascii.decode(header.value));
          }
        }
      }
      return ApnsResponse(status, utf8.decode(answer));
    } finally {
      await connection.finish().timeout(timeLimit, onTimeout: () {});
    }
  }
}
