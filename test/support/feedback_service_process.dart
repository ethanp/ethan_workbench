import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:workbench/feedback_service/feedback_service_client.dart';

/// The feedback service itself, run by node on a free port over a throwaway
/// folder. Its clock can be set ahead.
class FeedbackServiceProcess {
  FeedbackServiceProcess._(this.root, this.url, this._process, this._replies);

  static const password = 'long shared password';

  /// A picture as base64, as the service takes one.
  static final png = base64Encode([
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, //
  ]);

  static const _host = '''
import { createFeedbackServer } from './feedback_service/server.mjs';
import { FeedbackStore } from './feedback_service/feedback_store.mjs';
import { createInterface } from 'node:readline';
let ahead = 0;
const server = createFeedbackServer({ store: new FeedbackStore(process.argv[1]), password: process.argv[2], now: () => Date.now() + ahead, arrivalHoldMs: 100 });
server.listen(0, '127.0.0.1', () => console.log(server.address().port));
createInterface({ input: process.stdin }).on('line', (line) => { ahead = Number(line); console.log('set'); }).on('close', () => process.exit());
''';

  final Directory root;
  final String url;
  final Process _process;
  final StreamIterator<String> _replies;
  final http.Client _httpClient = http.Client();

  late final FeedbackServiceClient client = FeedbackServiceClient(
    urls: [url],
    password: password,
    httpClient: _httpClient,
  );

  /// From the package folder, as tests run.
  static Future<FeedbackServiceProcess> start() async {
    final Directory root = Directory.systemTemp.createTempSync(
      'feedback_service_',
    );
    final Process process = await Process.start('node', [
      '--input-type=module',
      '-e',
      _host,
      root.path,
      password,
    ]);
    unawaited(process.stderr.transform(utf8.decoder).forEach(stderr.write));
    final replies = StreamIterator(
      process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
    await replies.moveNext();
    return FeedbackServiceProcess._(
      root,
      'http://127.0.0.1:${replies.current}',
      process,
      replies,
    );
  }

  Future<void> stop() async {
    _httpClient.close();
    await _process.stdin.close();
    await _process.exitCode;
    root.deleteSync(recursive: true);
  }

  Future<void> setClockAhead(Duration ahead) async {
    _process.stdin.writeln(ahead.inMilliseconds);
    await _replies.moveNext();
  }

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

  /// Runs progress_hook.mjs as Claude Code would in the session started for
  /// [id].
  Future<({int exitCode, String stdout, String stderr})> progressHook(
    String id,
    Map<String, Object?> event, {
    Map<String, String> environment = const {},
  }) async {
    final Process hook = await Process.start(
      'node',
      ['feedback_service/progress_hook.mjs', id],
      environment: {
        'FEEDBACK_URLS': url,
        'FEEDBACK_PASSWORD': password,
        'FEEDBACK_CODE_ROOT': '',
        // A test run by a feedback session would inherit that session's.
        'FEEDBACK_COPY_COMMAND': '',
        ...environment,
      },
    );
    hook.stdin.write(jsonEncode({'transcript_path': '/none', ...event}));
    await hook.stdin.close();
    final (String printed, String complained) = await (
      hook.stdout.transform(utf8.decoder).join(),
      hook.stderr.transform(utf8.decoder).join(),
    ).wait;
    return (exitCode: await hook.exitCode, stdout: printed, stderr: complained);
  }
}
