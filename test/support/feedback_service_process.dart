import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:workbench/feedback_service/feedback_service_client.dart';
import 'package:workbench/feedback_service/server/feedback_server.dart';
import 'package:workbench/feedback_service/server/feedback_store.dart';
import 'package:workbench/mac_link/mac_link_socket.dart';
import 'package:workbench/release_train/feedback_copies.dart';
import 'package:workbench/session_hooks/hook_reply.dart';
import 'package:workbench/session_hooks/progress_hook.dart';

/// The feedback service itself, on a free port over a throwaway folder. Its
/// clock can be set ahead, and it can be restarted on what it has on disk.
class FeedbackServiceProcess._(final Directory root) {
  static const password = 'long shared password';

  /// A picture as base64, as the service takes one.
  static final png = base64Encode([
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, //
  ]);

  late HttpServer _server;
  late FeedbackServer _feedbackServer;
  late final String url = 'http://127.0.0.1:${_server.port}';

  /// What the service has logged, restarts included.
  final List<String> logged = [];
  Duration _ahead = Duration.zero;
  late final MacLinkPulse _macLinkPulse;
  http.Client _httpClient = http.Client();

  /// Of no use once the service is restarted: ask for it again.
  FeedbackServiceClient get client => FeedbackServiceClient(
    urls: [url],
    password: password,
    httpClient: _httpClient,
  );

  static Future<FeedbackServiceProcess> start({
    MacLinkPulse macLinkPulse = const MacLinkPulse(),
  }) async {
    final service = FeedbackServiceProcess._(
      Directory.systemTemp.createTempSync('feedback_service_'),
    ).._macLinkPulse = macLinkPulse;
    await service._listen(port: 0);
    return service;
  }

  Future<void> _listen({required int port}) async {
    _feedbackServer = FeedbackServer(
      store: await FeedbackStore.open(root.path, log: logged.add),
      password: password,
      now: () => DateTime.now().add(_ahead),
      arrivalHold: const Duration(milliseconds: 100),
      macLinkPulse: _macLinkPulse,
      log: logged.add,
    );
    _server = await _feedbackServer.listen(InternetAddress.loopbackIPv4, port);
  }

  /// Ends it and starts it again at the same address. [whileStopped] can change
  /// what it finds on disk.
  Future<void> restart({void Function()? whileStopped}) async {
    final int port = _server.port;
    // Its connections are to the server that ends here.
    _httpClient.close();
    await _feedbackServer.macRelay.close();
    await _server.close(force: true);
    whileStopped?.call();
    await _listen(port: port);
    _httpClient = http.Client();
  }

  /// Runs [action] while nothing answers at its address.
  Future<void> whileUnreachable(Future<Object?> Function() action) async {
    final int port = _server.port;
    _httpClient.close();
    _httpClient = http.Client();
    await _feedbackServer.macRelay.close();
    await _server.close(force: true);
    await action();
    await _listen(port: port);
  }

  Future<void> stop() async {
    _httpClient.close();
    await _feedbackServer.macRelay.close();
    await _server.close(force: true);
    root.deleteSync(recursive: true);
  }

  void setClockAhead(Duration ahead) => _ahead = ahead;

  /// The answer, whatever its status.
  Future<http.Response> call(String method, String path, [Object? body]) async {
    final request = http.Request(method, Uri.parse('$url$path'))
      ..headers['Authorization'] = 'Bearer $password';
    if (body != null) request.body = jsonEncode(body);
    return http.Response.fromStream(await _httpClient.send(request));
  }

  Future<Map<String, dynamic>> served(String path) async =>
      jsonDecode((await call('GET', path)).body) as Map<String, dynamic>;

  Future<Map<String, dynamic>> item(String id) => served('/feedback/$id');

  Future<List<Map<String, dynamic>>> listed([String query = '']) async =>
      ((await served('/feedback$query'))['feedback'] as List)
          .cast<Map<String, dynamic>>();

  Future<void> send(String id, [Map<String, Object?> fields = const {}]) =>
      call('PUT', '/feedback/$id', {
        'app': 'workouts',
        'message': 'Rest timer covers the set list',
        'sentAt': '2026-12-24T18:00:00Z',
        'platform': 'ios',
        ...fields,
      });

  /// What the progress hook answers [event] with, in the session started for
  /// [id].
  Future<({int exitCode, String stdout, String stderr})> progressHook(
    String id,
    Map<String, Object?> event, {
    FeedbackCopies? copies,
    String homeFolder = '/none',
    void Function(String said, String at, List<String> feedbackIds)?
    onSaidToSummarize,
  }) async {
    final HookReply reply =
        await ProgressHook(
          feedbackService: client,
          copies: copies,
          startedFor: id,
          homeFolder: homeFolder,
          summarizeLater: (said, {required at, required feedbackIds}) async =>
              onSaidToSummarize?.call(said, at, feedbackIds),
          // As Claude Code gives it: decoded, so its maps and lists are untyped.
        ).hear(
          jsonDecode(jsonEncode({'transcript_path': '/none', ...event}))
              as Map<String, dynamic>,
        );
    return (
      exitCode: reply.wakeNotice == null ? 0 : 2,
      stdout: reply.output == null ? '' : jsonEncode(reply.output),
      stderr: reply.wakeNotice ?? '',
    );
  }
}
