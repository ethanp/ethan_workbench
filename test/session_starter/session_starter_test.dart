import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';
import 'package:workbench/session_starter/claude_session.dart';
import 'package:workbench/session_starter/served_feedback.dart';
import 'package:workbench/session_starter/session_router.dart';
import 'package:workbench/session_starter/session_starter.dart';

import '../support/fake_starter_steps.dart';
import '../support/feedback_service_process.dart';

const atWork = 'aaaa1111-0000-4000-8000-000000000000';
const shortId = 'aaaa1111';
const toolCall = {
  'session_id': atWork,
  'hook_event_name': 'PreToolUse',
  'tool_name': 'Bash',
  'tool_input': {'command': 'ls', 'description': 'Look'},
};
const designs = ['A', 'B', 'C', 'D', 'E'];

late FeedbackServiceProcess service;
late FakeStarterSteps steps;

String newId() => const Uuid().v4();

/// One pass, [minutes] from now. Resolves to the feedback it did something for.
Future<String?> pass({num minutes = 0}) async {
  final ahead = Duration(milliseconds: (minutes * 60000).round());
  service.setClockAhead(ahead);
  try {
    return (await SessionStarter(
      feedbackService: service.client,
      steps: steps,
      log: (_) {},
    ).startNext(now: DateTime.now().add(ahead)))?.feedbackId;
  } finally {
    service.setClockAhead(Duration.zero);
  }
}

Future<void> followUp(
  String id,
  String text, {
  bool interrupt = false,
  Duration after = Duration.zero,
}) => service.call('PUT', '/feedback/$id/follow-ups/${newId()}', {
  'text': text,
  'sentAt': DateTime.now().add(after).toUtc().toIso8601String(),
  'interrupt': interrupt,
});

Future<void> report(String id, String step, [Map<String, Object?>? fields]) =>
    service.call('POST', '/feedback/$id/progress', {'step': step, ...?fields});

/// As the session's get_feedback does.
Future<void> read(String id) async =>
    service.call('POST', '/feedback/$id/read', {
      'messageIds': [
        for (final message
            in (await service.item(id))['conversation'] as List? ?? [])
          message['id'],
      ],
    });

Future<List<String>> said(String id) async => [
  for (final message in (await service.item(id))['conversation'] as List? ?? [])
    '${message['from']}: ${message['text']}',
];

Future<void> resolve(String id) =>
    service.call('POST', '/feedback/$id/resolve', {'resolution': 'done'});

Future<List<Map<String, dynamic>>> openQuestions() async =>
    ((await service.served('/questions'))['questions'] as List)
        .cast<Map<String, dynamic>>();

Future<void> handOverDesigns(String id) =>
    service.call('POST', '/feedback/$id/review', {
      'kind': 'design',
      'question': 'Which?',
      'options': [
        for (final label in designs) {'label': label},
      ],
      'pictures': [
        for (final label in designs)
          {'label': label, 'option': label, 'data': FeedbackServiceProcess.png},
      ],
    });

Future<void> answerDesigns(String id) async {
  final asked = (await openQuestions()).first;
  await service.call('POST', '/questions/$id/answer', {
    'id': asked['id'],
    'answers': {'Which?': 'B'},
  });
}

/// Claude's doubt whether the new item overlaps the session of [shortId].
Route unsure(List<JoinableSession> sessions) => routeFrom({
  'doubt': 'The message does not say which button.',
  'sessions': [
    {
      'session': shortId,
      'link': 'possible',
      'name': '',
      'why': 'Possibly the same screen.',
    },
  ],
}, sessions);

/// A first item with a session at work, and a second the user is asked about.
Future<(String, String, String?)> askedAboutSecond() async {
  final (first, second) = (newId(), newId());
  await service.send(first);
  await pass();
  await service.call('POST', '/feedback/$first/plan', {
    'summary': 'Dates overlap.',
    'steps': ['Fix', 'Ship'],
    'done': 1,
  });
  await service.send(second, {'message': 'Sync button label is unclear'});
  steps.router = unsure;
  final String? found = await pass();
  steps.router = null;
  return (first, second, found);
}

Future<List<Map<String, dynamic>>> routingQuestions() async => [
  for (final question in await openQuestions())
    if (question['questions'][0]['header'] == 'Route') question,
];

Future<int> answerRouting(String label) async {
  final asked = (await routingQuestions()).first;
  return (await service.call(
    'POST',
    '/questions/${asked['sessionId']}/answer',
    {
      'id': asked['id'],
      'answers': {asked['questions'][0]['question']: label},
    },
  )).statusCode;
}

void main() {
  setUp(() async {
    service = await FeedbackServiceProcess.start();
    steps = FakeStarterSteps();
  });
  tearDown(() => service.stop());

  test('one session at a time, oldest first, and a failed start is tried '
      'again', () async {
    final (older, newer) = (newId(), newId());
    await service.send(newer, {
      'app': 'books',
      'sentAt': '2026-12-24T19:00:00Z',
    });
    await service.send(older, {'sentAt': '2026-12-24T18:00:00Z'});
    steps
      ..isIsolated = false
      ..startFailure = const FormatException('Not logged in');
    await expectLater(pass(), throwsFormatException);
    expect((await service.listed()).first['startedAt'], isNull);

    steps.startFailure = null;
    expect(await pass(), older);
    // Its session works in the checkout, so the next waits for it.
    expect(await pass(), isNull);
    await resolve(older);
    expect(await pass(), newer);
    expect(steps.started, [older, newer]);
  });

  test('what an item says cannot change from just before its session starts, '
      'and can again when the start failed', () async {
    final id = newId();
    await service.send(id, {'message': 'Old words'});
    Future<int> edit() async => (await service.call(
      'PUT',
      '/feedback/$id/message',
      {'message': 'New words', 'editedBy': 'user'},
    )).statusCode;
    final editsWhileStarting = <int>[];
    steps
      ..whileStarting = ((_) async => editsWhileStarting.add(await edit()))
      ..startFailure = const FormatException('Not logged in');

    await expectLater(pass(), throwsFormatException);
    expect((await service.item(id))['canEdit'], isTrue);

    // It started all the same, and may have read the item.
    steps.listing = [
      ClaudeSession(
        id: shortId,
        name: 'Feedback ${id.substring(0, 8)}',
        state: 'working',
      ),
    ];
    await expectLater(pass(), throwsFormatException);
    expect(await edit(), 409);

    steps.startFailure = null;
    expect(await pass(), id);
    expect(editsWhileStarting, [409, 409, 409]);
    final Map<String, dynamic> item = await service.item(id);
    expect(item['message'], 'Old words');
    expect(item['status'], 'working');
  });

  test('whoever starts sessions hears of feedback and follow-ups as they '
      'arrive', () async {
    final client = service.client;
    final String nothingSeen = await client.awaitArrival('');
    expect(
      await client.awaitArrival(
        nothingSeen,
        wait: const Duration(milliseconds: 250),
      ),
      nothingSeen,
    );
    Future<String> heardOf(String seen, Future<void> Function() act) async {
      final Future<String> heard = client.awaitArrival(
        seen,
        wait: const Duration(seconds: 10),
      );
      await act();
      final String count = await heard.timeout(const Duration(seconds: 5));
      expect(count, isNot(seen));
      return count;
    }

    final String id = newId();
    final String sent = await heardOf(nothingSeen, () => service.send(id));
    await heardOf(sent, () => followUp(id, 'and the timer'));
  });

  test('a session the user stops is stopped by the Mac, and only a follow-up '
      'starts another', () async {
    final (id, sharing) = (newId(), newId());
    await service.send(id, {'sentAt': '2026-12-24T18:00:00Z'});
    await service.send(sharing, {'sentAt': '2026-12-24T18:01:00Z'});
    for (final held in [id, sharing]) {
      await service.call('POST', '/feedback/$held/start', {
        'claudeSession': shortId,
        'isIsolated': true,
      });
    }
    steps.knownSessions.add(shortId);
    await report(id, 'Running tests');
    expect((await service.call('POST', '/feedback/$id/stop')).statusCode, 200);

    // Not stopped yet: asked again on the next pass.
    await pass();
    expect((await service.item(id))['stopRequestedAt'], isNotNull);
    // The other item was not to be stopped, so a session takes it.
    steps
      ..state = 'stopped'
      ..newSessionIds = ['bbbb2222'];
    expect(await pass(), sharing);
    expect(steps.stopped, [shortId, shortId]);
    final stopped = await service.item(id);
    expect(stopped['status'], 'stopped');
    expect(stopped['stoppedByUserAt'], isNotNull);
    expect(stopped['progress']['step'], 'Running tests');

    await followUp(id, 'Go on');
    expect((await service.item(id))['status'], 'waiting');
  });

  test('stopping an item its session has yet to read takes it back, and that '
      'session goes on', () async {
    final (first, second) = (newId(), newId());
    await service.send(first);
    await pass();
    await report(first, 'Building');
    await service.send(second);
    steps.picks = shortId;
    await pass();
    await service.call('POST', '/feedback/$second/stop');

    // At once: it does not wait for the Mac.
    final takenBack = await service.item(second);
    expect(takenBack['takenBackAt'], isNotNull);
    expect(takenBack['status'], 'stopped');
    expect(takenBack['claudeSession'], isNull);
    expect((await service.progressHook(first, toolCall)).stdout, isEmpty);
    steps.started.clear();
    await pass();
    expect(steps.started, isEmpty, reason: 'it waits for the user');
    expect(steps.stopped, isEmpty, reason: 'it is on something else');
    expect((await service.item(first))['claudeSession'], shortId);

    await followUp(second, 'Start.');
    await pass();
    expect(steps.started, [second]);
    expect((await service.item(second))['takenBackAt'], isNull);
  });

  test('a follow-up can interrupt the session, which the Mac stops and '
      'continues', () async {
    final (id, sharing) = (newId(), newId());
    await service.send(id, {'sentAt': '2026-12-24T18:00:00Z'});
    await service.send(sharing, {'sentAt': '2026-12-24T18:01:00Z'});
    for (final held in [id, sharing]) {
      await service.call('POST', '/feedback/$held/start', {
        'claudeSession': shortId,
        'isIsolated': true,
      });
    }
    steps.knownSessions.add(shortId);
    await report(id, 'Working', {'activity': 'running'});
    await followUp(id, 'Wrong screen', interrupt: true);
    await followUp(sharing, 'Wrong screen', interrupt: true);

    // Would not stop: tried again, and not continued beside itself.
    await pass();
    expect(steps.resumed, isEmpty);
    steps.state = 'stopped';
    await pass();
    expect(steps.stopped, [shortId, shortId]);
    expect(steps.resumed, [shortId]);
    expect(steps.prompts.single, allOf(contains(id), contains(sharing)));
    for (final held in [id, sharing]) {
      final item = await service.item(held);
      expect(item['interruptRequestedAt'], isNull);
      expect(item['claudeSession'], shortId);
      expect(item['status'], 'working');
    }

    // One that cannot be continued stops, so that a new session takes its items.
    await followUp(id, 'Again', interrupt: true);
    steps.resumeFailure = const FormatException('gone');
    await pass();
    expect((await service.item(id))['status'], 'stopped');
  });

  test('a session that never began gives its feedback back, or says it is '
      'stuck', () async {
    final (stuck, waiting) = (newId(), newId());
    await service.send(stuck, {'sentAt': '2026-12-24T18:00:00Z'});
    await service.send(waiting, {
      'app': 'books',
      'sentAt': '2026-12-24T19:00:00Z',
    });
    steps
      ..newSessionIds = ['abc']
      ..isIsolated = false;
    Future<Map<String, dynamic>> stands() async => service.item(stuck);
    expect(await pass(), stuck);
    expect(await pass(minutes: 1), isNull);
    expect(await pass(minutes: 3), isNull);
    expect((await stands())['progress'], isNull);

    steps.state = 'blocked';
    expect(await pass(minutes: 3), isNull);
    expect((await stands())['progress']['step'], SessionStarter.stuckStep);
    expect((await stands())['progress']['note'], contains('claude attach abc'));

    steps.state = null;
    expect(await pass(minutes: 4), stuck);
    expect((await stands())['progress'], isNull);
    steps.state = 'stopped';
    expect(await pass(minutes: 8), stuck);
    // The third in a row to fail is the last: the next item gets its turn.
    steps.state = 'failed';
    expect(await pass(minutes: 12), waiting);
    expect((await stands())['status'], 'stopped');
    await resolve(waiting);
    expect(await pass(minutes: 20), isNull);
    await followUp(stuck, 'Try again', after: const Duration(minutes: 1));
    expect(await pass(minutes: 20), stuck);
  });

  test('a session that was cut off reads as stopped, and as working again when '
      'it goes on', () async {
    final String id = newId();
    await service.send(id);
    steps.newSessionIds = ['abc'];
    Future<Object?> status() async => (await service.item(id))['status'];
    await pass();
    await report(id, 'Reading main.dart');
    steps.state = null;
    await pass(minutes: 1);
    expect(await status(), 'working');
    await pass(minutes: 3);
    expect(await status(), 'stopped');
    expect(
      (await service.item(id))['progress']['step'],
      'Its session ended without finishing',
    );
    await report(id, 'Reading main.dart');
    expect(await status(), 'working');
  });

  test('a session waiting on its background work has not ended', () async {
    final String id = newId();
    await service.send(id);
    steps.newSessionIds = ['abc'];
    await pass();
    await report(id, 'Waiting on its background work');
    steps
      ..state = 'done'
      ..status = 'busy';
    await pass(minutes: 30);
    expect((await service.item(id))['status'], 'working');
    steps.status = 'idle';
    await pass(minutes: 30);
    expect((await service.item(id))['status'], 'stopped');
  });

  test(
    'an answered review continues the session that asked, under the step the '
    'answer leads to',
    () async {
      final String id = newId();
      await service.send(id, {'designFirst': true});
      await pass();
      await report(id, 'Reading');
      await handOverDesigns(id);
      expect(await pass(), isNull, reason: 'nothing is answered yet');
      await answerDesigns(id);
      steps.asker = const ClaudeSession(id: shortId, isIsolated: true);
      expect(await pass(), id);
      expect(steps.stopped, [shortId]);
      expect(steps.resumed, [shortId]);
      expect(steps.prompts.single, contains(id));
      final item = await service.item(id);
      expect(
        [item['status'], item['claudeSession'], item['designFirstStep']],
        ['working', shortId, 'build'],
      );
    },
  );

  test('a session that cannot be continued is stopped before a new one starts, '
      'in the same pass', () async {
    final String id = newId();
    await service.send(id, {'designFirst': true});
    await pass();
    await handOverDesigns(id);
    await answerDesigns(id);
    steps
      ..asker = const ClaudeSession(id: shortId, isIsolated: true)
      ..resumeFailure = const FormatException('gone')
      ..newSessionIds = ['bbbb2222'];
    expect(await pass(), id);
    expect(steps.stopped, [shortId, shortId]);
    expect((await service.item(id))['claudeSession'], 'bbbb2222');
  });

  test('new feedback starts a session at once, and the next joins it if it '
      'fits', () async {
    final (first, second, third) = (newId(), newId(), newId());
    await service.send(first);
    await pass();
    expect(steps.asked, isEmpty, reason: 'nobody is at work');

    await service.send(second);
    steps.picks = shortId;
    await pass();
    expect(steps.started, [first]);
    expect(steps.asked, [
      [(shortId, 1)],
    ]);
    expect(steps.shared, [(second, first)]);
    final given = await service.item(second);
    expect(
      [given['status'], given['claudeSession'], given['isNewToSession']],
      ['working', shortId, true],
    );
    expect(given['sharedSession'], {
      'id': first,
      'isUnread': true,
      'reason': 'Shares the set list.',
    });

    await service.send(third);
    steps.picks = null;
    await pass();
    expect(steps.started, [first, third]);
  });

  test('a session is told of new feedback until it has read it, and reports on '
      'it only then', () async {
    final (first, second) = (newId(), newId());
    await service.send(first);
    await pass();
    await service.send(second);
    steps.picks = shortId;
    await pass();
    final told = (await service.progressHook(first, toolCall)).stdout;
    expect(told, contains(second));
    expect(
      (await service.item(second))['progress']['step'],
      contains('reads it next'),
    );
    // Also when it was about to stop, even after an earlier wake.
    final stopping = await service.progressHook(first, {
      'session_id': atWork,
      'hook_event_name': 'Stop',
      'last_assistant_message': 'Done.',
    });
    expect(stopping.exitCode, 2);
    expect(stopping.stderr, contains(second));
    // The notice comes back as a prompt; the user did not type it.
    await service.progressHook(first, {
      'session_id': atWork,
      'hook_event_name': 'UserPromptSubmit',
      'prompt': stopping.stderr,
    });
    expect(await said(second), isEmpty);

    await read(second);
    expect((await service.item(second))['isNewToSession'], isNull);
    expect((await service.progressHook(first, toolCall)).stdout, isEmpty);
    expect((await service.item(second))['progress']['step'], 'Look');

    // It goes on with the second once the first is done, and hears of
    // follow-ups to it.
    await resolve(first);
    await followUp(second, 'Bigger');
    expect(
      (await service.progressHook(first, toolCall)).stdout,
      contains(second),
    );
  });

  test('feedback a session never read goes to one of its own', () async {
    final (first, second) = (newId(), newId());
    await service.send(first);
    await pass();
    await report(first, 'Reading');
    await service.send(second);
    steps.picks = shortId;
    await pass();
    steps.started.clear();
    steps.state = 'done';
    await pass(minutes: 0.4);
    expect(steps.started, isEmpty, reason: 'it may be waking up');
    steps.state = 'blocked';
    await pass(minutes: 0.6);
    expect(steps.started, [second], reason: 'it does not go round again');
  });

  test('a session that plans what it was given has taken it, and one in a very '
      'long step does not keep new feedback waiting', () async {
    final (first, second, third) = (newId(), newId(), newId());
    await service.send(first);
    await pass();
    await report(first, 'Building');
    steps.picks = shortId;
    await service.send(second);
    await pass();
    await service.call('POST', '/feedback/$second/plan', {
      'summary': 'Dates overlap.',
      'steps': ['Fix it'],
      'done': 0,
    });
    await service.send(third);
    await pass();
    steps
      ..picks = null
      ..started.clear();
    await pass(minutes: 9);
    expect(steps.started, isEmpty);
    await pass(minutes: 11);
    expect(steps.started, [third]);
  });

  test('a session takes a new item only for something shared that can be '
      'named, and doubt asks', () {
    final sessions = [
      for (final claudeSession in ['near', 'far'])
        JoinableSession(
          claudeSession: claudeSession,
          items: [
            ServedFeedback({
              'progress': {
                'plan': [
                  {'title': 'Fix', 'doneAt': null},
                  if (claudeSession == 'far') {'title': 'Ship'},
                ],
              },
            }),
          ],
        ),
    ];
    Route route(Map<String, String> near, Map<String, String> far) =>
        routeFrom({
          'doubt': '',
          'sessions': [
            {'session': 'near', 'why': '', 'name': '', ...near},
            {'session': 'far', 'why': '', 'name': '', ...far},
          ],
        }, sessions);
    const none = {'link': 'none'};
    const sharing = {'link': 'shared', 'name': 'the rest timer'};
    expect(route(none, none).session, isNull);
    expect(route(sharing, sharing).session!.claudeSession, 'near');
    expect(route(none, {'link': 'shared', 'name': ' '}).doubt!['candidates'], [
      {'claudeSession': 'far', 'note': 'No shared screen found. 2 steps left.'},
      {'claudeSession': 'near', 'note': 'No shared screen found. 1 step left.'},
    ]);
  });

  test('doubt asks the user, holds nothing up, and the answer is '
      'followed', () async {
    final (first, second, found) = await askedAboutSecond();
    expect(found, second);
    expect(steps.shared, isEmpty);
    final asked = (await routingQuestions()).single;
    expect(
      asked['questions'][0]['question'],
      'Which session should fix "Sync button label is unclear"?',
    );
    expect(asked['context'], 'The message does not say which button.');
    expect((await service.item(second))['status'], 'waiting');

    // Another item does not wait behind it.
    final String third = newId();
    await service.send(third);
    steps.newSessionIds = ['cccc3333'];
    expect(await pass(), third);

    expect(await answerRouting('Whichever'), 400);
    expect(await answerRouting('With: Dates overlap.'), 200);
    expect(await routingQuestions(), isEmpty);
    steps
      ..asked.clear()
      ..started.clear();
    await pass();
    expect(steps.asked, isEmpty, reason: 'it was decided');
    expect(steps.started, isEmpty);
    expect(steps.shared, [(second, first)]);
  });

  test('an item the user keeps apart gets its own session', () async {
    final (_, second, _) = await askedAboutSecond();
    await answerRouting('Its own session');
    steps.started.clear();
    await pass();
    expect(steps.started, [second]);
  });

  test('an item the user says nothing about for two minutes gets its own '
      'session', () async {
    final (_, second, _) = await askedAboutSecond();
    steps.started.clear();
    expect(await pass(minutes: 1.9), isNull);
    await pass(minutes: 2.1);
    expect(steps.started, [second]);
    expect(steps.asked.length, 1, reason: 'asked once');
  });

  test('a session picked after it stopped taking items leaves the item its '
      'own, and says so', () async {
    final (_, second, _) = await askedAboutSecond();
    await answerRouting('With: Dates overlap.');
    steps
      ..state = 'done'
      ..started.clear();
    await pass();
    expect(steps.started, [second]);
    expect((await said(second)).last, contains('could no longer take it'));
  });

  test('a follow-up on an item being asked about withdraws the '
      'question', () async {
    final (_, second, _) = await askedAboutSecond();
    await followUp(second, 'Bigger too');
    expect(await routingQuestions(), isEmpty);
    steps.started.clear();
    await pass();
    expect(steps.started, [second]);
    expect(steps.asked.length, 1);
  });

  test('a session that handed over a review leaves the list once another has '
      'taken the item on', () async {
    final String id = newId();
    await service.send(id, {'designFirst': true});
    await pass();
    await handOverDesigns(id);
    final String name = 'Feedback ${id.substring(0, 8)}';
    var hasSecond = false;
    List<ClaudeSession> listed(String state) => [
      ClaudeSession(id: shortId, name: name, state: state, startedAt: 1),
      if (hasSecond)
        ClaudeSession(id: 'bbbb2222', name: name, state: state, startedAt: 2),
    ];
    steps.listing = listed('blocked');
    await pass();
    expect(steps.removed, isEmpty, reason: 'nothing is picked yet');

    await answerDesigns(id);
    steps.newSessionIds = ['bbbb2222'];
    await pass();
    hasSecond = true;
    steps.listing = listed('working');
    await pass();
    expect(steps.removed, isEmpty, reason: 'it is left to end its turn');
    steps.listing = listed('blocked');
    await pass();
    expect(steps.removed, [shortId]);
  });

  test('a finished session is stopped after 10 quiet minutes, and no other '
      'is', () async {
    final (resolved, open) = (newId(), newId());
    await service.send(resolved);
    await resolve(resolved);
    await service.send(open);
    final DateTime now = DateTime.now();
    ClaudeSession session(
      String claudeSession,
      String feedbackId, {
      String state = 'done',
      String status = 'idle',
      int? pid = 1,
    }) => ClaudeSession(
      id: claudeSession,
      name: 'Feedback ${feedbackId.substring(0, 8)}',
      state: state,
      status: status,
      pid: pid,
    );
    steps.listing = [
      session('done-open', open),
      session('done-resolved', resolved),
      session('working-resolved', resolved, state: 'working'),
      session('blocked-resolved', resolved, state: 'blocked'),
      session('working-open', open, state: 'working'),
      session('blocked-open', open, state: 'blocked'),
      session('busy-resolved', resolved, status: 'busy'),
      session('not-running', resolved, pid: null),
      session('just-quiet', resolved),
      session('never-spoke', resolved),
      const ClaudeSession(
        id: 'the-users',
        state: 'done',
        status: 'idle',
        pid: 1,
      ),
    ];
    for (final each in steps.listing!) {
      if (each.id == 'never-spoke') continue;
      steps.conversationAt[each.id] = now.subtract(
        Duration(minutes: each.id == 'just-quiet' ? 9 : 11),
      );
    }
    await SessionStarter(
      feedbackService: service.client,
      steps: steps,
      log: (_) {},
    ).stopFinishedSessions(now: now);
    expect(steps.stopped, [
      'done-open',
      'done-resolved',
      'working-resolved',
      'blocked-resolved',
    ]);
  });

  test('a session can hand back what it was given', () async {
    final (first, second) = (newId(), newId());
    await service.send(first);
    await pass();
    await service.send(second);
    steps.picks = shortId;
    await pass();
    await read(second);
    await service.call('POST', '/feedback/$second/hand-back');
    final handedBack = await service.item(second);
    expect(
      [handedBack['status'], handedBack['startedAt'], handedBack['progress']],
      ['waiting', null, null],
    );
    steps.started.clear();
    await pass();
    expect(steps.started, [second]);
  });

  test(
    'a router that fails, or a copy that cannot be shared, leaves feedback a '
    'session of its own',
    () async {
      final (first, second, third) = (newId(), newId(), newId());
      await service.send(first);
      await pass();
      await service.send(second);
      steps.router = (_) => throw const FormatException('No answer');
      await pass();
      expect(steps.started, [first, second]);
      await service.send(third);
      steps
        ..router = null
        ..picks = shortId
        ..shareFailure = const FormatException('No copy');
      await pass();
      expect(steps.started, [first, second, third]);
      expect((await service.item(third))['isNewToSession'], isNull);
    },
  );

  test('only a session in the middle of something, with room, takes new '
      'feedback', () async {
    await service.send(newId());
    await pass();
    steps.picks = shortId;
    for (final String? state in ['blocked', 'done', null]) {
      final String id = newId();
      await service.send(id);
      steps
        ..state = state
        ..asked.clear();
      await pass();
      expect(steps.asked, isEmpty, reason: '$state would not hear of it');
      await resolve(id);
    }
    steps.state = 'working';
    for (int count = 1; count < maxOpenItems; count += 1) {
      await service.send(newId());
      steps.asked.clear();
      await pass();
      expect(steps.asked, [
        [(shortId, count)],
      ]);
    }
    await service.send(newId());
    steps.asked.clear();
    await pass();
    expect(steps.asked, isEmpty, reason: 'it is full');
  });

  for (final kept in ['designFirst', 'ownSession']) {
    test('a session on $kept feedback takes nothing else', () async {
      await service.send(newId(), {kept: true});
      await pass();
      await service.send(newId());
      steps.picks = shortId;
      await pass();
      expect(steps.asked, isEmpty);
    });
  }

  test('only new feedback joins', () {
    expect(const ServedFeedback({}).canJoin, isTrue);
    for (final Map<String, dynamic> json in [
      {'designFirst': true},
      {'hasHadSession': true},
      {'ownSession': true},
      {
        'conversation': [
          {'text': 'Also this'},
        ],
      },
    ]) {
      expect(ServedFeedback(json).canJoin, isFalse, reason: '$json');
    }
  });

  test('the router sees what an item says and how far each session is', () {
    final asked = routingQuestion(
      const ServedFeedback({
        'app': 'books',
        'message': '',
        'hasScreenshot': true,
        'screenshotMarkup': {
          'marks': [
            {'note': 'Cut off'},
            <String, dynamic>{},
          ],
        },
      }),
      [
        const JoinableSession(
          claudeSession: shortId,
          items: [
            ServedFeedback({
              'app': 'books',
              'message': 'Dates',
              'progress': {
                'plan': [
                  {'title': 'Fix', 'doneAt': 'x'},
                ],
                'files': ['a.dart'],
              },
            }),
          ],
        ),
      ],
    );
    expect(asked, contains('Cut off'));
    expect(asked, contains('"isDone": true'));
  });

  test('the limit counts sessions just started, and none that have '
      'finished', () {
    final now = DateTime.now();
    ClaudeSession session(
      String? state, {
      String id = 'b2',
      String? status,
      Duration startedAgo = Duration.zero,
      String name = 'Feedback 1234abcd',
    }) => ClaudeSession(
      id: id,
      name: name,
      state: state,
      status: status,
      startedAt: now.subtract(startedAgo).millisecondsSinceEpoch,
    );
    bool takes(ClaudeSession session) => session.takesASlot({'a1'}, now);
    for (final state in ['working', 'blocked', null]) {
      expect(takes(session(state)), isTrue, reason: '$state');
    }
    const long = Duration(hours: 2);
    expect(takes(session('blocked', startedAgo: long)), isFalse);
    for (final state in ['done', 'failed', 'stopped']) {
      expect(takes(session(state)), isFalse, reason: state);
    }
    expect(takes(session('working', name: 'Another session')), isFalse);
    expect(
      takes(session('working', status: 'idle', startedAgo: long)),
      isFalse,
      reason: 'finished, though still called working',
    );
    expect(takes(session('working', status: 'busy', startedAgo: long)), isTrue);
    expect(
      takes(session('working', id: 'a1', status: 'idle', startedAgo: long)),
      isTrue,
      reason: 'between turns on an open item',
    );
  });
}
