import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/feedback_service/random_id.dart';
import 'package:workbench/session_hooks/hook_reply.dart';

import '../support/feedback_session.dart';

void main() {
  late FeedbackSession session;
  setUp(() async => session = await FeedbackSession.start());
  tearDown(() => session.stop());

  Map<String, Object?> dialog(String? sessionId, {String? preview}) => {
    'session_id': sessionId,
    'hook_event_name': 'PermissionRequest',
    'tool_name': 'AskUserQuestion',
    'tool_input': {
      'questions': [
        {
          'question': 'Which color?',
          'options': [
            {'label': 'Red', 'preview': ?preview},
            {'label': 'Blue'},
          ],
        },
      ],
    },
  };

  String entry(Map<String, Object?> part) =>
      '${jsonEncode({
        'message': {
          'content': [part],
        },
      })}\n';

  Map<String, dynamic> decisionOf(HookReply reply) =>
      (reply.output!['hookSpecificOutput'] as Map)['decision']
          as Map<String, dynamic>;

  /// A hook event for a permission prompt, in a session whose app shows
  /// prompts.
  ({Map<String, Object?> event, void Function() settle}) permissionPrompt(
    String tool,
    Map<String, Object?> input, {
    bool isShown = true,
  }) {
    session.file(
      '.claude/sessions/$pid.json',
      utf8.encode(jsonEncode({'status': isShown ? 'waiting' : 'busy'})),
    );
    String call(String id) =>
        entry({'type': 'tool_use', 'id': id, 'name': tool, 'input': input});
    String result(String id) =>
        entry({'type': 'tool_result', 'tool_use_id': id, 'content': 'done'});
    // The same call was made, and allowed, before.
    final transcript = File(path.join(session.home.path, '${randomId()}.jsonl'))
      ..writeAsStringSync(call('earlier') + result('earlier') + call('this'));
    return (
      event: {
        'session_id': randomId(),
        'transcript_path': transcript.path,
        'hook_event_name': 'PermissionRequest',
        'tool_name': tool,
        'tool_input': input,
      },
      settle: () =>
          transcript.writeAsStringSync(result('this'), mode: FileMode.append),
    );
  }

  test(
    'an answer to a dialog question goes back to the session, once',
    () async {
      final waiting = session.hook(dialog(randomId()));
      final question = await session.firstOpenQuestion();
      expect(question['title'], 'Active');
      expect(await session.answer(question, 'Blue'), 200);

      final reply = await waiting;
      expect(reply.wakeNotice, isNull);
      expect(decisionOf(reply)['updatedInput']['answers'], {
        'Which color?': 'Blue',
      });
      expect(await session.openQuestions(), isEmpty);
      expect(await session.answer(question, 'Blue'), 409);
    },
  );

  test(
    'a reply ending in a question wakes the session with the answer',
    () async {
      final waiting = session.hook({
        'session_id': randomId(),
        'hook_event_name': 'Stop',
        'last_assistant_message': 'Done.\n\nDeploy it?',
      });
      final question = await session.firstOpenQuestion();
      expect(question['context'], 'Done.');
      await session.answer(question, 'Yes');
      expect((await waiting).wakeNotice, contains('Answer: Yes'));
    },
  );

  test(
    'answering in the session withdraws the question and ends the wait',
    () async {
      final sessionId = randomId();
      final waiting = session.hook(dialog(sessionId));
      await session.firstOpenQuestion();
      await session.hook({
        'session_id': sessionId,
        'hook_event_name': 'PostToolUse',
        'tool_name': 'AskUserQuestion',
      });
      final reply = await waiting;
      expect(reply.output, isNull);
      expect(reply.wakeNotice, isNull);
      expect(await session.openQuestions(), isEmpty);
      final done = await session.hook({
        'session_id': sessionId,
        'hook_event_name': 'Stop',
        'last_assistant_message': 'All done.',
      });
      expect(done.wakeNotice, isNull);
    },
  );

  test(
    'a permission prompt shows the whole request and can only be denied',
    () async {
      final prompt = permissionPrompt('Bash', {
        'command': 'rm -rf build\ngit push',
        'description': 'Tidy up',
      });
      final waiting = session.hook(prompt.event);
      final question = await session.firstOpenQuestion();
      final asked = question['questions'][0];
      expect(asked['question'], endsWith('\n\nrm -rf build\ngit push'));
      expect(
        [for (final option in asked['options']) option['label']],
        ['Deny'],
      );
      // Even "Allow" is an instruction that comes with the denial.
      await session.answer(question, 'Allow');
      final decision = decisionOf(await waiting);
      expect(decision['behavior'], 'deny');
      expect(decision['message'], endsWith('saying: Allow'));
    },
  );

  test('a prompt settled in the session leaves the list, whatever else the session does', () async {
    final prompt = permissionPrompt('ExitPlanMode', {
      'plan': '# Plan\n1. Do it',
    });
    final waiting = session.hook(prompt.event);
    expect(
      (await session.firstOpenQuestion())['questions'][0]['question'],
      endsWith('1. Do it'),
    );
    await session.hook({
      'session_id': prompt.event['session_id'],
      'hook_event_name': 'Stop',
      'last_assistant_message': 'Waiting on a subagent.',
    });
    expect(await session.openQuestions(), hasLength(1));
    prompt.settle();
    expect((await waiting).output, isNull);
    expect(await session.openQuestions(), isEmpty);
  });

  test('a prompt nobody could answer is left to the session', () async {
    final prompt = permissionPrompt('Bash', {'command': 'ls'}, isShown: false);
    expect((await session.hook(prompt.event)).output, isNull);
  });

  test(
    'a request of any length is listed whole, and can be turned down',
    () async {
      final command = 'echo ${'x' * 2000000} && rm -rf build';
      final waiting = session.hook(
        permissionPrompt('Bash', {'command': command}).event,
      );
      final question = await session.firstOpenQuestion();
      expect(question['questions'][0]['question'], endsWith('\n\n$command'));
      await session.answer(question, 'Deny');
      expect(decisionOf(await waiting)['behavior'], 'deny');
    },
  );

  test('a question says how many steps wait for it', () async {
    final transcript = File(path.join(session.home.path, 'steps.jsonl'));
    String checklist(String text) => entry({
      'type': 'tool_use',
      'name': 'mcp__hearthbot__update_progress_checklist',
      'input': {'text': text},
    });
    Future<Object?> heldUpBy(Map<String, Object?> event) async {
      final sessionId = randomId();
      final waiting = session.hook({
        ...event,
        'session_id': sessionId,
        'transcript_path': transcript.path,
      });
      final Object? held = (await session
          .firstOpenQuestion())['questions'][0]['stepsHeldUp'];
      await session.hook({
        'session_id': sessionId,
        'hook_event_name': 'UserPromptSubmit',
      });
      await waiting;
      return held;
    }

    const reply = {
      'hook_event_name': 'Stop',
      'last_assistant_message': 'Deploy it?',
    };
    expect(await heldUpBy(dialog(null)), 1);
    expect(await heldUpBy(reply), 0);

    transcript.writeAsStringSync(
      checklist('Old\n\n○ a\n○ b\n○ c\n○ d') +
          checklist('New\n\n✓ a\n✱ b\n○ c\n○ d'),
    );
    expect(await heldUpBy(dialog(null)), 3);
    expect(await heldUpBy(reply), 3);
    expect(await heldUpBy({...dialog(null), 'agent_id': 'a1'}), 1);

    transcript.writeAsStringSync(
      checklist('New\n\n✓ a\n✓ b'),
      mode: FileMode.append,
    );
    expect(await heldUpBy(dialog(null)), 1);
  });

  test('two prompts of one session are listed side by side', () async {
    final first = permissionPrompt('Bash', {'command': 'a'});
    final second = permissionPrompt('Bash', {'command': 'b'});
    second.event['session_id'] = first.event['session_id'];
    final waiting = [session.hook(first.event), session.hook(second.event)];
    while ((await session.openQuestions()).length < 2) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    first.settle();
    second.settle();
    await waiting.wait;
    expect(await session.openQuestions(), isEmpty);
  });

  test(
    'a question in a message to the user is sent back to be asked as a dialog',
    () async {
      Future<Object?> replyTo(String text) async {
        final reply = await session.hook({
          'session_id': randomId(),
          'hook_event_name': 'PostToolUse',
          'tool_name': 'mcp__hearthbot__post_message',
          'tool_input': {'text': text},
        });
        return (reply.output?['hookSpecificOutput']
            as Map?)?['additionalContext'];
      }

      expect(
        await replyTo('**Can I apply the migration?** It adds a column.'),
        contains('AskUserQuestion'),
      );
      expect(
        await replyTo('Should I publish it at `me/repo`?'),
        contains('AskUserQuestion'),
      );
      expect(
        await replyTo('Which one, A or B?\n\nI would pick A.'),
        contains('AskUserQuestion'),
      );
      expect(
        await replyTo(
          'Every (?) opens now, and "Ready to go?" is gone. See [it](https://x.test/?a=1).',
        ),
        isNull,
      );
      expect(await replyTo('Run `ls a?` to check.'), isNull);
    },
  );

  test("a dialog's pictures can be read while it waits", () async {
    final sessionId = randomId();
    final picture = session.file('option a.png', pictureBytes(''));
    final waiting = session.hook(
      dialog(sessionId, preview: '![Red]($picture) ![Missing](/no/such.png)'),
    );
    final question = await session.firstOpenQuestion();
    expect(question['pictures'], [
      {'label': 'Red', 'prompt': 0, 'option': 'Red'},
    ]);
    final route = '/questions/${question['sessionId']}/pictures/0';
    var served = await session.service.call('GET', route);
    while (served.statusCode == 404) {
      served = await session.service.call('GET', route);
    }
    expect(served.headers['content-type'], 'image/png');
    expect(served.bodyBytes, pictureBytes(''));

    await session.hook({
      'session_id': sessionId,
      'hook_event_name': 'SessionEnd',
    });
    await waiting;
    expect((await session.service.call('GET', route)).statusCode, 404);
  });
}
