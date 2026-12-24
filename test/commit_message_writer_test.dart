import 'dart:convert';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:workbench/commit/commit_message_writer.dart';
import 'package:workbench/commit/uncommitted_file_diff.dart';

void main() {
  test('a huge diff fits the proxy limit and keeps the small edits', () async {
    final requests = <http.Request>[];
    final message =
        await _writerReplying({
          'message': ' Add retry \n',
        }, requests: requests).write(
          repoName: 'sample',
          files: [
            // Quotes and emoji cost more bytes on the wire than characters.
            _file('generated.json', List.filled(40000, '"key": "🎉",')),
            for (var index = 0; index < 500; index++)
              _file('lib/part_$index.dart', ['final part$index = $index;']),
            _file('lib/retry.dart', ['void retryUpload() {}']),
          ],
          recentSubjects: const ['improve commits'],
        );

    expect(message, 'Add retry');
    expect(
      requests.single.bodyBytes.length,
      lessThan(LlmProxy.maxRequestBytes),
    );
    expect(_userPrompt(requests.single), contains('+void retryUpload() {}'));
    expect(_userPrompt(requests.single), contains('- improve commits'));
  });

  test('contents of env and key files are not sent, their names are', () async {
    final requests = <http.Request>[];
    await _writerReplying({'message': 'Add config'}, requests: requests).write(
      repoName: 'sample',
      files: [
        _file('.env.local', ['TOKEN=hunter2']),
        _file('certs/server.pem', ['hunter2']),
        _file('.env.example', ['TOKEN=<token>']),
      ],
      recentSubjects: const [],
    );

    final String prompt = _userPrompt(requests.single);
    expect(prompt, isNot(contains('hunter2')));
    expect(prompt, contains('certs/server.pem'));
    expect(prompt, contains('TOKEN=<token>'));
  });

  test('credentials in ordinary source are blanked out, code is not', () async {
    final requests = <http.Request>[];
    const secret = 'hunter2hunter2';
    const code = [
      'final token = await readToken();',
      "final String tokenLabel = strings.token;",
      'if (passwordField.isEmpty) return;',
      r"headers['Authorization'] = 'Bearer $token';",
      'https://example.com/path@2x.png',
      'TOKEN=<token>',
    ];
    await _writerReplying({'message': 'Add login'}, requests: requests).write(
      repoName: 'sample',
      files: [
        _file('lib/login.dart', [
          "const clientSecret = '$secret';",
          '"api_key": "$secret",',
          "headers['x-auth-token'] = '$secret';",
          'export SERVER_PASSWORD=$secret',
          'postgres://ethan:$secret@db/app',
          'Authorization: Bearer $secret',
          'call(ghp_${secret}hunter2hunter2)',
          '-----BEGIN RSA PRIVATE KEY-----',
          secret,
          '-----END RSA PRIVATE KEY-----',
          ...code,
        ]),
      ],
      recentSubjects: const [],
    );

    final String prompt = _userPrompt(requests.single);
    expect(prompt, isNot(contains('hunter2')));
    expect(prompt, contains("const clientSecret = '[redacted]';"));
    for (final line in code) {
      expect(prompt, contains('+$line'));
    }
  });

  test('a rejected token and an empty reply each say what failed', () async {
    Future<String> write(CommitMessageWriter writer) => writer.write(
      repoName: 'sample',
      files: [
        _file('a.dart', ['class A {}']),
      ],
      recentSubjects: const [],
    );

    await expectLater(
      write(_writerReplying({}, statusCode: 401)),
      throwsA(
        isA<LlmException>().having(
          (failure) => failure.message,
          'message',
          contains('LLM_APP_SECRET'),
        ),
      ),
    );
    await expectLater(
      write(_writerReplying({'message': '  '})),
      throwsA(isA<LlmException>()),
    );
  });
}

String _userPrompt(http.Request request) =>
    (jsonDecode(request.body)['messages'] as List).last['content'] as String;

UncommittedFileDiff _file(String filePath, List<String> contentLines) =>
    UncommittedFileDiff.untracked(
      relativePath: filePath,
      contentLines: contentLines,
      isBinary: false,
    );

CommitMessageWriter _writerReplying(
  Map<String, String> reply, {
  int statusCode = 200,
  List<http.Request>? requests,
}) => CommitMessageWriter(
  llmProxy: LlmProxy(
    resolveBaseUrl: () async => 'http://proxy.test',
    appName: 'workbench',
    appSecret: 'secret',
    httpClient: MockClient((request) async {
      requests?.add(request);
      return http.Response(
        jsonEncode({
          'choices': [
            {
              'message': {'content': jsonEncode(reply)},
            },
          ],
        }),
        statusCode,
      );
    }),
  ),
);
