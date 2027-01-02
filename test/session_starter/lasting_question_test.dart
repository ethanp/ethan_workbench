import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/feedback_service/random_id.dart';
import 'package:workbench/session_hooks/hook_reply.dart';
import 'package:workbench/session_hooks/question_hook.dart';
import 'package:workbench/session_starter/claude_session.dart';
import 'package:workbench/session_starter/session_starter.dart';

import '../support/fake_starter_steps.dart';
import '../support/feedback_service_process.dart';

const _asked = 'Refund them all?';
const _claudeSession = 'aaaa1111-0000-4000-8000-000000000000';
const _shortId = 'aaaa1111';
const _afterADay = Duration(hours: 25);

void main() {
  late FeedbackServiceProcess service;
  late FakeStarterSteps steps;
  late Directory home;
  late String id;
  late bool isProcessAlive;

  /// Whether Claude Code's time limit has ended the waiting hook, which it then
  /// hears nothing more of.
  late bool isHookCutOff;

  void listSession({String? state, String? status, int? pid}) =>
      steps.listing = [
        ClaudeSession(
          id: _shortId,
          sessionId: _claudeSession,
          state: state,
          status: status,
          pid: pid,
        ),
      ];

  setUp(() async {
    service = await FeedbackServiceProcess.start();
    steps = FakeStarterSteps();
    home = Directory.systemTemp.createTempSync('claude_home_');
    isProcessAlive = true;
    isHookCutOff = false;
    id = randomId();
    await service.send(id);
    await service.call('POST', '/feedback/$id/start', {
      'claudeSession': _shortId,
      'isIsolated': true,
    });
    await service.call('POST', '/feedback/$id/plan', {
      'summary': 'Refunds.',
      'steps': ['Look', 'Fix'],
      'done': 1,
    });
    listSession(state: 'blocked', status: 'waiting', pid: 1);
  });
  tearDown(() async {
    await service.stop();
    home.deleteSync(recursive: true);
  });

  Future<HookReply> hook(Map<String, Object?> event) =>
      QuestionHook(
        feedbackService: service.client,
        homeFolder: home.path,
        claudeProcessId: pid,
        isProcessAlive: (_) =>
            isHookCutOff ? throw const _CutOff() : isProcessAlive,
        pollEvery: const Duration(milliseconds: 20),
      ).hear(
        jsonDecode(
          jsonEncode({
            'session_id': _claudeSession,
            'cwd': '/work/Active',
            'transcript_path': '/none',
            ...event,
          }),
        ) as Map<String, dynamic>,
      );

  Future<HookReply> askInADialog() => hook({
    'hook_event_name': 'PermissionRequest',
    'tool_name': 'AskUserQuestion',
    'tool_input': {
      'questions': [
        {
          'question': _asked,
          'options': [
            {'label': 'Yes'},
            {'label': 'No'},
          ],
        },
      ],
    },
  });

  Future<List<Map<String, dynamic>>> listed() async =>
      ((await service.served('/questions'))['questions'] as List)
          .cast<Map<String, dynamic>>();

  Future<Map<String, dynamic>> firstListed() async {
    for (;;) {
      final List<Map<String, dynamic>> open = await listed();
      if (open.isNotEmpty) return open.first;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  /// A dialog whose hook Claude Code ended at its time limit.
  Future<Map<String, dynamic>> askedAndCutOff() async {
    final Future<void> cutOff = expectLater(
      askInADialog(),
      throwsA(isA<_CutOff>()),
    );
    final Map<String, dynamic> question = await firstListed();
    isHookCutOff = true;
    await cutOff;
    isHookCutOff = false;
    return question;
  }

  Future<int> answer(
    Map<String, dynamic> question, [
    String text = 'Yes',
  ]) async => (await service.call(
    'POST',
    '/questions/${question['sessionId']}/answer',
    {
      'id': question['id'],
      'answers': {_asked: text},
    },
  )).statusCode;

  Future<StartedWork?> pass({Duration ahead = _afterADay}) async {
    service.setClockAhead(ahead);
    return SessionStarter(
      feedbackService: service.client,
      steps: steps,
      log: (_) {},
    ).startNext(now: DateTime.now().add(ahead));
  }

  /// The pass that gives the session its bay, and the one that finds no hook has
  /// come for the answer since.
  Future<StartedWork?> passesPastTheHook({Duration ahead = _afterADay}) async {
    await pass(ahead: ahead);
    return pass(ahead: ahead + const Duration(minutes: 1));
  }

  Future<List<String>> said() async => [
    for (final message
        in (await service.item(id))['conversation'] as List? ?? [])
      '${message['from']}: ${message['text']}',
  ];

  test('a question stays listed after a day, its hook ended and the service '
      'restarted', () async {
    final Map<String, dynamic> question = await askedAndCutOff();
    service.setClockAhead(_afterADay);
    await service.restart();

    expect(await listed(), [question]);
    expect(question['title'], 'Feedback ${id.substring(0, 8)}');
    expect(await pass(), isNull);
    expect(await listed(), hasLength(1));
  });

  test('a late answer reaches the session that still waits, once', () async {
    final Map<String, dynamic> question = await askedAndCutOff();
    service.setClockAhead(_afterADay);
    expect(await answer(question), 200);
    expect(await listed(), isEmpty);
    expect(await answer(question, 'No'), 409);

    final StartedWork? work = await pass(
      ahead: _afterADay + const Duration(minutes: 1),
    );
    expect([work?.claudeSession, work?.isContinued], [_shortId, true]);
    expect(steps.resumed, isEmpty, reason: 'its hook may still take it');
    await pass(ahead: _afterADay + const Duration(minutes: 2));
    expect(steps.stopped, [_shortId]);
    expect(steps.resumed, [_shortId]);
    expect(steps.started, isEmpty);
    // What the user said is read as theirs, not told by the starter.
    expect(steps.prompts.single, isNot(contains('Yes')));
    expect(await said(), ['claude: $_asked', 'user: Yes']);
    final Map<String, dynamic> item = await service.item(id);
    expect(item['status'], 'working');
    expect(item['question'], isNull);
    expect(item['progress']['plan'], hasLength(2));

    await pass(ahead: _afterADay + const Duration(minutes: 3));
    expect(steps.resumed, hasLength(1));
  });

  test('a session whose process is gone keeps its question, does not read as '
      'ended, and goes on with the answer', () async {
    final Future<HookReply> waiting = askInADialog();
    final Map<String, dynamic> question = await firstListed();
    isProcessAlive = false;
    await hook({'hook_event_name': 'SessionEnd'});
    await waiting;
    listSession(state: 'stopped');

    await pass();
    expect(await listed(), [question]);
    expect((await service.item(id))['status'], 'working');

    await answer(question);
    await pass(ahead: _afterADay + const Duration(minutes: 1));
    expect(steps.resumed, [_shortId]);
  });

  test('a new session gets the question and answer when Claude Code no longer '
      'has the one that asked', () async {
    final Map<String, dynamic> question = await askedAndCutOff();
    steps
      ..listing = []
      ..newSessionIds = ['bbbb2222'];
    await answer(question);
    await pass();
    expect(steps.started, [id]);
    expect((await service.item(id))['claudeSession'], 'bbbb2222');
    expect(await said(), ['claude: $_asked', 'user: Yes']);
  });

  test(
    'a new session takes over when the one that asked cannot be resumed',
    () async {
      final Map<String, dynamic> question = await askedAndCutOff();
      steps
        ..resumeFailure = const FileSystemException('broken')
        ..newSessionIds = ['bbbb2222'];
      await answer(question);
      await passesPastTheHook();
      expect(steps.started, [id]);
    },
  );

  test('no second session starts beside one that would not stop', () async {
    final Map<String, dynamic> question = await askedAndCutOff();
    steps.stopFailure = const FileSystemException('still running');
    await answer(question);
    expect(await passesPastTheHook(), isNull);
    expect(steps.started, isEmpty);
    expect(steps.resumed, isEmpty);
    expect((await service.item(id))['status'], 'stopped');
  });

  test('an answer its hook takes is not brought again', () async {
    final Future<HookReply> waiting = askInADialog();
    final Map<String, dynamic> question = await firstListed();
    await answer(question);
    // Gives its session a bay, without which the hook gets nothing.
    await pass(ahead: Duration.zero);
    expect((await waiting).output, isNotNull);
    await pass();
    expect(steps.resumed, isEmpty);
    expect(steps.started, isEmpty);
    expect((await service.item(id))['status'], 'working');
  });

  test(
    'an answer in the session removes the question after its hook ended',
    () async {
      await askedAndCutOff();
      await hook({
        'hook_event_name': 'PostToolUse',
        'tool_name': 'AskUserQuestion',
      });
      expect(await listed(), isEmpty);
      expect((await service.item(id))['question'], isNull);
    },
  );

  test(
    'a withdrawal the service did not hear is told by the next hook',
    () async {
      await askedAndCutOff();
      await service.whileUnreachable(
        () => hook({
          'hook_event_name': 'PostToolUse',
          'tool_name': 'AskUserQuestion',
        }),
      );
      expect(await listed(), hasLength(1));
      await hook({'hook_event_name': 'SessionEnd'});
      expect(await listed(), isEmpty);
    },
  );

  test(
    'closing the item or stopping its session removes the question',
    () async {
      for (final route in ['resolve', 'stop']) {
        final String itemId = randomId();
        await service.send(itemId);
        await service.call('POST', '/feedback/$itemId/start', {
          'claudeSession': 'cccc3333',
        });
        final String questionId = randomId();
        await service.call('PUT', '/questions/$questionId', {
          'id': questionId,
          'claudeSession': 'cccc3333-0000',
          'questions': [
            {'question': _asked},
          ],
        });
        expect(await listed(), hasLength(1));
        await service.call('POST', '/feedback/$itemId/$route', {
          'resolution': 'done',
        });
        if (route == 'stop') {
          await service.call('POST', '/feedback/$itemId/stopped');
        }
        expect(await listed(), isEmpty, reason: route);
      }
    },
  );

  test(
    'another item of the session that asks does not read as ended',
    () async {
      final String shared = randomId();
      await service.send(shared);
      await service.call('POST', '/feedback/$shared/start', {
        'claudeSession': _shortId,
        'isIsolated': true,
      });
      await askedAndCutOff();
      listSession(state: 'stopped');
      await pass();
      expect((await service.item(shared))['status'], 'working');
    },
  );

  test('a follow-up to a session that is gone gets a new session, which closes '
      'the question', () async {
    await askedAndCutOff();
    listSession(state: 'stopped');
    steps.newSessionIds = ['bbbb2222'];
    await service.call('PUT', '/feedback/$id/follow-ups/${randomId()}', {
      'text': 'Leave the refunds',
      'sentAt': DateTime.now().toUtc().toIso8601String(),
    });
    await pass();
    expect(steps.started, [id]);
    expect(await listed(), isEmpty);
  });

  test('a picture of a question outlasts a service restart', () async {
    final String questionId = randomId();
    final Map<String, Object?> asked = {
      'id': questionId,
      'claudeSession': _claudeSession,
      'questions': [
        {'question': _asked},
      ],
      'pictures': [
        {'label': 'Before', 'prompt': 0},
      ],
    };
    Future<Object?> missing() async => (jsonDecode(
      (await service.call('PUT', '/questions/$questionId', asked)).body,
    ) as Map)['missingPictures'];
    expect(await missing(), [0]);
    await service.call('PUT', '/questions/$questionId/pictures/0', {
      'data': FeedbackServiceProcess.png,
    });
    await service.restart();
    expect(await missing(), isEmpty);
    expect(
      (await service.call(
        'GET',
        '/questions/$questionId/pictures/0',
      )).bodyBytes,
      base64Decode(FeedbackServiceProcess.png),
    );
  });

  test('a permission prompt on an item still goes with its hook', () async {
    final String promptId = randomId();
    await service.call('PUT', '/questions/$promptId', {
      'id': promptId,
      'claudeSession': _claudeSession,
      'title': 'Feedback ${id.substring(0, 8)}',
      'questions': [
        {'header': 'Permission', 'question': 'Allow this\n\nls'},
      ],
    });
    expect(await listed(), hasLength(1));
    await service.restart();
    expect(await listed(), isEmpty);
  });
}

class const _CutOff() implements Exception;
