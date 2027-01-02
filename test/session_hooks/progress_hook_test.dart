import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/feedback_service/random_id.dart';
import 'package:workbench/release_train/feedback_copies.dart';
import 'package:workbench/session_hooks/said_summarizer.dart';

import '../support/feedback_session.dart';

/// The copies of the code, whose side is tested with them.
class _CopiesStandIn(@override final String root)
    extends Fake
    implements FeedbackCopies {
  List<String> changedFiles = [];
  bool isLanded = false;

  @override
  Future<UnlandedChanges> changes(String id) async => UnlandedChanges(
    files: changedFiles,
    fingerprint: changedFiles.isEmpty ? '' : 'one',
  );

  @override
  Future<Map<String, Object>?> changesSoFar(
    String id, {
    required String since,
    List<CommitRange> earlier = const [],
  }) async => null;

  @override
  Future<bool> hasLanded(String id, {required String since}) async => isLanded;

  @override
  Object? landedInputs(String id) => {'Flutter/app/lib/a.dart': '0' * 64};
}

void main() {
  late FeedbackSession session;
  setUp(() async => session = await FeedbackSession.start());
  tearDown(() => session.stop());

  const atWork = 'aaaa1111-0000-4000-8000-000000000000';
  const shortId = 'aaaa1111';
  const look = {
    'hook_event_name': 'PreToolUse',
    'tool_name': 'Bash',
    'tool_input': {'command': 'ls'},
  };

  Future<({int exitCode, String stdout, String stderr})> hook(
    String id,
    Map<String, Object?> event,
  ) => session.service.progressHook(id, event);

  Future<String> startedItem({String? claudeSession}) async {
    final id = randomId();
    await session.service.send(id);
    await session.post('/feedback/$id/start', {
      'claudeSession': ?claudeSession,
    });
    return id;
  }

  Future<dynamic> progressOf(String id) async =>
      (await session.service.item(id))['progress'];

  String entry(Map<String, Object?> fields) => '${jsonEncode(fields)}\n';

  test(
    'what is said is summarized once, and the summary kept beside it',
    () async {
      final id = await startedItem();
      const said = 'The list rebuilds on every tick, so it jumps.';
      final transcript = session.file(
        'transcript.jsonl',
        utf8.encode(
          entry({
            'type': 'assistant',
            'timestamp': '2026-12-24T18:00:00Z',
            'message': {
              'content': [
                {'type': 'text', 'text': said},
              ],
            },
          }),
        ),
      );
      final asked = <({String said, String at, List<String> ids})>[];
      for (var call = 0; call < 2; call++) {
        await session.service.progressHook(
          id,
          {...look, 'transcript_path': transcript},
          onSaidToSummarize: (said, at, ids) {
            asked.add((said: said, at: at, ids: ids));
          },
        );
      }
      expect(
        [asked.single.said, asked.single.at],
        [said, '2026-12-24T18:00:00Z'],
      );
      expect(asked.single.ids, [id]);

      final claude = session.file(
        'claude',
        utf8.encode('#!/bin/sh\ncat > /dev/null\necho "Found why it jumps."\n'),
      );
      Process.runSync('chmod', ['+x', claude]);
      // It may be written after its session is over.
      await session.post('/feedback/$id/resolve', {
        'resolution': 'Fixed.',
        'changeSummary': 'Fixed the jump.',
      });
      await SaidSummarizer(
        feedbackService: session.service.client,
        environment: {'CLAUDE_BIN': claude},
      ).summarize(said, at: asked.single.at, feedbackIds: asked.single.ids);

      final kept = await session.service.item('$id/work');
      expect(kept['sessions'].single['progress']['diary'].single, {
        'at': '2026-12-24T18:00:00Z',
        'text': said,
        'summary': 'Found why it jumps.',
      });
    },
  );

  test('a tool call of a feedback session is reported with its step, note and what it is doing', () async {
    final id = await startedItem();
    final transcript = session.file(
      'transcript.jsonl',
      utf8.encode(
        entry({
          'type': 'assistant',
          'timestamp': '2026-12-24T18:00:00Z',
          'message': {
            'content': [
              {'type': 'text', 'text': 'Found the cause.'},
            ],
          },
        }),
      ),
    );
    Future<void> before(String tool, Map<String, Object?> input) => hook(id, {
      'hook_event_name': 'PreToolUse',
      'tool_name': tool,
      'tool_input': input,
      'transcript_path': transcript,
    });
    Future<Object?> run(String command) async {
      await before('Bash', {'command': command});
      return (await progressOf(id))['spans'].last['activity'];
    }

    await before('Bash', {
      'command': 'flutter test',
      'description': 'Run the tests',
    });
    final progress = await progressOf(id);
    expect(progress['spans'].last['activity'], 'testing');
    expect(
      [progress['step'], progress['note'], progress['diary'][0]['at']],
      ['Run the tests', 'Found the cause.', '2026-12-24T18:00:00Z'],
    );
    // Naming a command is not running it.
    expect(
      await run('cat infra/deploy.sh; git log --grep commit; rg "git push" .'),
      'reading',
    );
    expect(
      await run("python3 - <<'EOF'\nprint('x; git commit')\nEOF"),
      'running',
    );
    expect(
      await run('git -C "\$repo" add . && git -C "\$repo" commit -qm "fix"'),
      'shipping',
    );
    expect(
      await run(
        'cd app && RENDER_DIR=out ../scripts/timed_test test/a_test.dart',
      ),
      'testing',
    );
    expect(await run('rg "flutter test" .'), 'reading');
    expect(
      await run('Flutter/workbench/scripts/workbench wait j1'),
      'shipping',
    );
    await before('Edit', {'file_path': '/work/app/lib/a.dart'});
    expect((await progressOf(id))['spans'].last['activity'], 'changing');
  });

  test('a session is kept with what the Claude apps know it by, also once resolved', () async {
    final id = await startedItem(claudeSession: shortId);
    final Directory home = await Directory.systemTemp.createTemp('claude_home');
    addTearDown(() => home.delete(recursive: true));
    final records = Directory('${home.path}/.claude/sessions')
      ..createSync(recursive: true);
    File('${records.path}/1.json').writeAsStringSync('{half');
    File('${records.path}/2.json').writeAsStringSync(
      jsonEncode({'sessionId': atWork, 'bridgeSessionId': 'session_01abc'}),
    );

    await session.service.progressHook(id, {
      ...look,
      'session_id': atWork,
    }, homeFolder: home.path);
    await session.post('/feedback/$id/resolve', {
      'resolution': 'Done.',
      'changeSummary': 'Done.',
    });

    expect((await session.service.item(id))['claudeAppSession'], {
      'remoteControlId': 'session_01abc',
    });
  });

  test('the tokens of a session count each model call once, its subagents included, and given feedback from then on', () async {
    final sessionId = randomId();
    final startedFor = await startedItem(
      claudeSession: sessionId.substring(0, 8),
    );
    final given = randomId();
    await session.service.send(given);
    String modelCall(String id, String at, int written) => entry({
      'type': 'assistant',
      'timestamp': at,
      'message': {
        'id': id,
        'usage': {
          'input_tokens': 2,
          'cache_creation_input_tokens': 100,
          'cache_read_input_tokens': 1000,
          'output_tokens': written,
        },
        'content': [
          {'type': 'text', 'text': 'Looking.'},
        ],
      },
    });
    // A reply is one entry per part, and the count of what was written grows.
    final transcript = File(path.join(session.home.path, '$sessionId.jsonl'))
      ..writeAsStringSync(
        modelCall('one', '2020-01-01T00:00:00Z', 1) +
            modelCall('one', '2020-01-01T00:00:01Z', 40),
      );
    session.file(
      '$sessionId/subagents/agent-a.jsonl',
      utf8.encode(modelCall('two', '2020-01-01T00:00:02Z', 5)),
    );
    await session.post('/feedback/$given/start', {
      'claudeSession': sessionId.substring(0, 8),
      'hasJoined': true,
    });
    await session.post('/feedback/$given/plan', {
      'steps': ['Read it'],
      'done': 0,
    });
    final soon = DateTime.now().toUtc().add(const Duration(seconds: 1));
    transcript.writeAsStringSync(
      '${modelCall('three', soon.toIso8601String(), 7)}'
      '{"type":"assistant","message":{"usage"',
      mode: FileMode.append,
    );

    const read = {
      'hook_event_name': 'PreToolUse',
      'tool_name': 'Read',
      'tool_input': <String, Object>{},
    };
    await hook(startedFor, {
      ...read,
      'session_id': sessionId,
      'transcript_path': transcript.path,
    });
    expect((await progressOf(startedFor))['tokens'], {
      'newInput': 306,
      'reread': 3000,
      'written': 52,
    });
    expect((await progressOf(given))['tokens'], {
      'newInput': 102,
      'reread': 1000,
      'written': 7,
    });
    // A report without a count, as when the transcript cannot be read, keeps the last one.
    await hook(startedFor, {...read, 'session_id': sessionId});
    expect((await progressOf(startedFor))['tokens']['written'], 52);
  });

  test('work is landed once the copy records it, however the ship was run', () async {
    final id = await startedItem();
    final copies = _CopiesStandIn(
      path.join(session.home.path, '.feedback_copies'),
    );
    session.file('.feedback_copies/${id.substring(0, 8)}/.complete', const []);
    Future<dynamic> after(String command) async {
      await session.service.progressHook(id, {
        'hook_event_name': 'PostToolUse',
        'tool_name': 'Bash',
        'tool_input': {'command': command},
        'tool_response': {'stdout': ''},
      }, copies: copies);
      return progressOf(id);
    }

    await after('ls');
    copies.changedFiles = ['Flutter/app/lib/a.dart'];
    var progress = await after('python3 edit.py');
    expect(progress['files'], ['Flutter/app/lib/a.dart']);
    // A ship in the background ends its command before the release train lands.
    progress = await after('bash x/feedback-copy.sh ship abc');
    expect(progress['landedAt'], isNull);
    copies
      ..changedFiles = []
      ..isLanded = true;
    // Any later report finds the copy's record of it.
    await session.service.progressHook(id, {
      'hook_event_name': 'PreToolUse',
      'tool_name': 'mcp__workbench__deploy_history',
      'tool_input': <String, Object>{},
    }, copies: copies);
    progress = await progressOf(id);
    expect(progress['landedAt'], isNotNull);
    expect(progress['landedInputs'].keys, ['Flutter/app/lib/a.dart']);
    expect(progress['files'], ['Flutter/app/lib/a.dart']);
  });

  test('what the user types into the session is kept with the replies to it, and nothing the machine typed', () async {
    final id = await startedItem();
    Future<void> type(String prompt) =>
        hook(id, {'hook_event_name': 'UserPromptSubmit', 'prompt': prompt});
    Future<void> reply(String message) => hook(id, {
      'hook_event_name': 'Stop',
      'last_assistant_message': message,
    });
    await type('Handle one piece of feedback.\n\nFeedback id: $id');
    await session.post('/feedback/$id/resolve', {'resolution': 'Moved it'});
    await reply('Moved it, as the result says.');
    expect(await session.said(id), isEmpty);

    await type('<task-notification>\n<task-id>1</task-id>');
    await type('<!-- reply 1 -->\n> the timer\n\nmake it smaller');
    await reply('It is smaller now.');
    await reply('Nothing more to do.');
    expect(await session.said(id), [
      'user: > the timer\n\nmake it smaller',
      'claude: It is smaller now.',
    ]);
  });

  test('an answer is kept once, whether given in Workbench, in the session, or reported by both', () async {
    final id = await startedItem();
    final title = 'Feedback ${id.substring(0, 8)}';
    Future<void> askAndAnswer(
      String question,
      String header,
      String answer,
    ) async {
      final sessionId = randomId();
      await session.service.call('PUT', '/questions/$sessionId', {
        'id': 'q',
        'title': title,
        'questions': [
          {'question': question, 'header': header},
        ],
      });
      await session.post('/questions/$sessionId/answer', {
        'id': 'q',
        'answers': {question: answer},
      });
    }

    Future<void> dialogAnswered(Map<String, String> answers) => hook(id, {
      'hook_event_name': 'PostToolUse',
      'tool_name': 'AskUserQuestion',
      'tool_input': <String, Object>{},
      'tool_response': {'answers': answers},
    });

    await askAndAnswer('Which color? ![Red](/a/red.png)', 'Color', 'Blue');
    await dialogAnswered({'Which color? ![Red](/a/red.png)': 'Blue'});
    await dialogAnswered({'Which size?': 'Small'});
    await hook(id, {
      'hook_event_name': 'Stop',
      'last_assistant_message': 'Built it.\n\nDeploy it?',
    });
    await askAndAnswer('Deploy it?', 'Reply', 'Yes');
    await askAndAnswer(
      'Allow this in its session, or turn it down here\n\nrm -rf build',
      'Permission',
      'Deny',
    );

    expect(await session.said(id), [
      'claude: Which color?',
      'user: Blue',
      'claude: Which size?',
      'user: Small',
      'claude: Built it.\n\nDeploy it?',
      'user: Yes',
      'claude: Asked for permission:\n\nrm -rf build',
      'user: Deny',
    ]);
  });

  test("an agent's follow-up reaches the session at work, told apart from the user's", () async {
    final id = await startedItem();
    await session.tool('follow_up_feedback', {
      'id': id,
      'text': 'Also the header',
    });

    final String told = (await hook(id, look)).stdout;
    expect(told, contains('Another agent added a follow-up'));
    expect(told, contains(id));
    expect(told, isNot(contains('The user added a follow-up')));

    await session.tool('get_feedback', {'id': id});
    expect((await hook(id, look)).stdout, isEmpty);
  });

  test('a follow-up reaches the session at work, which cannot resolve before reading it', () async {
    final id = await startedItem();
    final messageId = randomId();
    expect((await hook(id, look)).stdout, isEmpty);

    const markup = {
      'marks': [
        {'number': 1, 'kind': 'point', 'x': 1, 'y': 2, 'note': 'here'},
      ],
    };
    final png = base64Encode(pictureBytes());
    final pictures = [
      {'pngBase64': png, 'markedPngBase64': png, 'markup': markup},
      {'pngBase64': png},
    ];
    Future<int> send() => session.followUp(
      id,
      'Also the header',
      messageId: messageId,
      pictures: pictures,
    );
    expect(await send(), 200);
    expect(await send(), 200);
    final [message] = await session.conversationOf(id);
    final sent = message['pictures'];
    expect(sent[0]['markup'], markup);
    for (final file in [
      sent[0]['file'],
      sent[0]['markedFile'],
      sent[1]['file'],
    ]) {
      final picture = await session.service.call(
        'GET',
        '/feedback/$id/pictures/$file',
      );
      expect(picture.bodyBytes, pictureBytes());
    }

    expect((await hook(id, look)).stdout, contains('get_feedback'));
    const stopped = {
      'hook_event_name': 'Stop',
      'last_assistant_message': 'Done.',
    };
    expect((await hook(id, stopped)).exitCode, 2);
    expect(
      (await hook(id, {...stopped, 'stop_hook_active': true})).exitCode,
      0,
    );
    Future<int> resolve() =>
        session.post('/feedback/$id/resolve', {'resolution': 'Moved it'});
    expect(await resolve(), 409);

    Future<Map<String, dynamic>> only() async =>
        (await session.conversationOf(id)).first;
    expect((await only())['isAwaitingPickUp'], isTrue);

    Future<void> read() => session.post('/feedback/$id/read', {
      'messageIds': [messageId],
    });
    await read();
    final Object? pickedUpAt = (await only())['pickedUpAt'];
    expect(pickedUpAt, isNotNull);
    expect((await only())['isAwaitingPickUp'], isNull);
    await read();
    expect(
      (await only())['pickedUpAt'],
      pickedUpAt,
      reason: 'the first time it was read',
    );
    expect((await hook(id, look)).stdout, isEmpty);
    expect(await resolve(), 200);
  });

  test('time with a dialog open counts as waiting for the user', () async {
    final id = await startedItem();
    const dialog = {
      'tool_name': 'AskUserQuestion',
      'tool_input': {'questions': <Object>[]},
    };
    Future<List<Object?>> activities() async => [
      for (final span in (await progressOf(id))['spans']) span['activity'],
    ];

    await hook(id, {'hook_event_name': 'PreToolUse', ...dialog});
    expect(await activities(), ['waiting']);
    await hook(id, {
      'hook_event_name': 'PostToolUse',
      ...dialog,
      'tool_response': {
        'answers': {'Which one?': 'The second'},
      },
    });
    expect(await activities(), ['waiting', 'reading']);
  });

  test('a session that stopped unresolved is followed by a new one once the user writes', () async {
    final id = await startedItem();
    await hook(id, {
      'hook_event_name': 'Stop',
      'last_assistant_message': 'I could not find it.',
    });
    const later = Duration(minutes: 5);
    expect(await session.startNext(ahead: later), isNull);
    await session.followUp(id, 'It is on the second tab');
    expect(
      await session.startNext(),
      isNull,
      reason: 'its own session is being told',
    );
    expect(await session.startNext(ahead: later), id);
    expect(await session.said(id), [
      'claude: I could not find it.',
      'user: It is on the second tab',
    ]);
  });

  test('a shared session speaks only for what it still works on', () async {
    final first = await startedItem(claudeSession: shortId);
    final second = await startedItem(claudeSession: shortId);
    await hook(first, {
      'session_id': atWork,
      'hook_event_name': 'PostToolUse',
      'tool_name': 'Bash',
      'tool_input': {'command': 'node --test'},
      'tool_response': {'stdout': ''},
    });
    expect(
      [(await progressOf(first))['step'], (await progressOf(second))['step']],
      ['Running node --test', 'Running node --test'],
    );

    // Reopened, the first belongs to another session. This one must not speak for it.
    await session.post('/feedback/$first/resolve', {'resolution': 'Moved it'});
    await session.followUp(first, 'Not there');
    expect(
      (await hook(first, {...look, 'session_id': atWork})).stdout,
      isEmpty,
    );
    await session.post('/feedback/$first/start', {'claudeSession': 'ffffffff'});
    await session.post('/feedback/$first/progress', {
      'step': 'Another session',
    });
    final stopping = await hook(first, {
      'session_id': atWork,
      'hook_event_name': 'Stop',
      'last_assistant_message': 'Which one?',
    });
    expect(stopping.exitCode, 0);
    final reopened = await session.service.item(first);
    expect(
      [reopened['status'], reopened['progress']['step']],
      ['working', 'Another session'],
    );
    expect((await session.service.item(second))['status'], 'stopped');
    expect(await session.said(first), ['claude: Moved it', 'user: Not there']);
    expect(await session.said(second), ['claude: Which one?']);
  });

  test(
    'a turn that ends with background work pending does not read as stopped',
    () async {
      final id = await startedItem(claudeSession: 'abcd1234');
      const stop = {
        'hook_event_name': 'Stop',
        'session_id': 'abcd1234-0000',
        'last_assistant_message': 'Waiting.',
      };
      Future<Object?> status() async =>
          (await session.service.item(id))['status'];
      await hook(id, {
        ...stop,
        'background_tasks': [
          {'id': 'b1', 'type': 'shell', 'status': 'running'},
        ],
      });
      expect(await status(), 'working');
      await hook(id, {
        ...stop,
        'background_tasks': <Object>[],
        'session_crons': <Object>[],
      });
      expect(await status(), 'stopped');
    },
  );
}
