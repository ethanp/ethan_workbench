// What a test of the session side does with the feedback service: the user's
// part in Workbench, and Claude Code's runs of the MCP tools and hooks.
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:workbench/feedback_mcp/feedback_mcp_server.dart';
import 'package:workbench/feedback_service/random_id.dart';
import 'package:workbench/session_hooks/hook_reply.dart';
import 'package:workbench/session_hooks/question_hook.dart';
import 'package:workbench/tooling/this_process.dart';

import 'feedback_service_process.dart';

/// The bytes of a picture, ending in [name] so that it can be told apart.
List<int> pictureBytes([String name = 'pixels']) => [
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, //
  ...utf8.encode(name),
];

class const ToolReply({
  required final bool isError,
  required final String text,

  /// The bytes of each picture, as text.
  required final List<String> images,
});

/// Claude Code's side of one test: a service of its own and a home folder.
class FeedbackSession._(
  final FeedbackServiceProcess service,

  /// Where the hooks look for Claude Code's files, and the test puts its own.
  final Directory home,
) {
  static Future<FeedbackSession> start() async => FeedbackSession._(
    await FeedbackServiceProcess.start(),
    Directory.systemTemp.createTempSync('claude_home_'),
  );

  late final FeedbackMcpServer _mcpServer = FeedbackMcpServer(
    feedbackService: service.client,
    copies: null,
  );

  Future<void> stop() async {
    await service.stop();
    home.deleteSync(recursive: true);
  }

  /// A file of [bytes] under the home folder.
  String file(String name, List<int> bytes) =>
      (File(path.join(home.path, name))
            ..createSync(recursive: true)
            ..writeAsBytesSync(bytes))
          .path;

  Future<ToolReply> tool(String name, Map<String, Object?> arguments) async {
    final Map<String, dynamic>? reply = await _mcpServer.handle(
      jsonDecode(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'tools/call',
          'params': {'name': name, 'arguments': arguments},
        }),
      ) as Map<String, dynamic>,
    );
    final result = reply!['result'] as Map<String, dynamic>;
    final content = (result['content'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    return ToolReply(
      isError: result['isError'] as bool,
      text: [
        for (final block in content)
          if (block['type'] == 'text') block['text'] as String,
      ].join('\n'),
      images: [
        for (final block in content)
          if (block['type'] == 'image')
            latin1.decode(base64Decode(block['data'] as String)),
      ],
    );
  }

  /// Runs the question hook on [event], as Claude Code would.
  Future<HookReply> hook(Map<String, Object?> event) =>
      QuestionHook(
        feedbackService: service.client,
        homeFolder: home.path,
        claudeProcessId: pid,
        isProcessAlive: isProcessAlive,
        pollEvery: const Duration(milliseconds: 20),
      ).hear(
        jsonDecode(
          jsonEncode({
            'cwd': '/work/Active',
            'transcript_path': '/none',
            ...event,
          }),
        ) as Map<String, dynamic>,
      );

  Future<List<Map<String, dynamic>>> openQuestions() async =>
      ((await service.served('/questions'))['questions'] as List<dynamic>)
          .cast<Map<String, dynamic>>();

  Future<Map<String, dynamic>> firstOpenQuestion() async {
    for (;;) {
      final open = await openQuestions();
      if (open.isNotEmpty) return open.first;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  /// The user's answer in Workbench; resolves to the service's status code.
  Future<int> answer(Map<String, dynamic> question, String text) async {
    final asked = (question['questions'] as List<dynamic>).first as Map;
    return (await service.call(
      'POST',
      '/questions/${question['sessionId']}/answer',
      {
        'id': question['id'],
        'answers': {asked['question']: text},
      },
    )).statusCode;
  }

  Future<int> post(String route, [Object? body]) async =>
      (await service.call('POST', route, body)).statusCode;

  /// Takes what the service says comes next, as the session starter does,
  /// [ahead] of now. Resolves to its id.
  Future<String?> startNext({Duration ahead = Duration.zero}) async {
    await service.setClockAhead(ahead);
    try {
      final next = (await service.served('/next'))['feedback'] as Map?;
      if (next == null) return null;
      await post('/feedback/${next['id']}/start', <String, Object?>{});
      return next['id'] as String;
    } finally {
      await service.setClockAhead(Duration.zero);
    }
  }

  Future<int> followUp(
    String id,
    String text, {
    String? messageId,
    List<Object?>? pictures,
  }) async => (await service.call(
    'PUT',
    '/feedback/$id/follow-ups/${messageId ?? randomId()}',
    {
      'text': text,
      'sentAt': DateTime.now().toUtc().toIso8601String(),
      'pictures': ?pictures,
    },
  )).statusCode;

  Future<List<Map<String, dynamic>>> conversationOf(String id) async =>
      ((await service.item(id))['conversation'] as List<dynamic>? ?? const [])
          .cast<Map<String, dynamic>>();

  Future<List<String>> said(String id) async => [
    for (final message in await conversationOf(id))
      '${message['from']}: ${message['text']}',
  ];
}
