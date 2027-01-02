import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/dashboard/dashboard_alerts.dart';
import 'package:workbench/deploy/deploy_queue.dart';
import 'package:workbench/factory/factory_pipeline.dart';
import 'package:workbench/factory/factory_report.dart';
import 'package:workbench/factory/release_train.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/feedback_service/random_id.dart';
import 'package:workbench/session_bays/answer_wait.dart';
import 'package:workbench/session_bays/bay_hold.dart';
import 'package:workbench/session_starter/claude_session.dart';
import 'package:workbench/session_starter/session_starter.dart';

import '../support/fake_starter_steps.dart';
import '../support/feedback_service_process.dart';

/// Claude Code with every session it was asked to start, each with an id of its
/// own, in the state a test last gave it.
class _Sessions extends FakeStarterSteps {
  final Map<String, ClaudeSession> byId = {};

  void put(
    String claudeSession, {
    String state = 'working',
    String status = 'busy',
  }) => byId[claudeSession] = ClaudeSession(
    id: claudeSession,
    sessionId: _fullId(claudeSession),
    name: 'Feedback x',
    state: state,
    status: status,
    pid: state == 'stopped' ? null : 1,
  );

  @override
  Future<({String? claudeSession, bool isIsolated})> startSession(
    feedback,
  ) async {
    final claudeSession = 'session${byId.length + 1}';
    started.add(feedback.id);
    put(claudeSession);
    return (claudeSession: claudeSession, isIsolated: true);
  }

  @override
  Future<List<ClaudeSession>> claudeSessions() async => [...byId.values];

  @override
  Future<void> stopSession(String claudeSession) async {
    await super.stopSession(claudeSession);
    put(claudeSession, state: 'stopped', status: 'idle');
  }

  @override
  Future<void> resumeSession(ClaudeSession session, String prompt) async {
    await super.resumeSession(session, prompt);
    put(session.id);
  }
}

String _fullId(String claudeSession) => '$claudeSession-0000';

const _trainHold = BayHold(BayHoldCause.releaseTrain, 'the release train');

void main() {
  late FeedbackServiceProcess service;
  late _Sessions steps;
  int sentCount = 0;

  setUp(() async {
    service = await FeedbackServiceProcess.start();
    steps = _Sessions();
  });
  tearDown(() => service.stop());

  Future<List<String>> pass({Duration ahead = Duration.zero}) async {
    service.setClockAhead(ahead);
    final starter = SessionStarter(
      feedbackService: service.client,
      steps: steps,
      log: (_) {},
    );
    final List<String> found = [];
    for (
      StartedWork? work = await starter.startNext(
        now: DateTime.now().add(ahead),
      );
      work != null;
      work = await starter.startNext(now: DateTime.now().add(ahead))
    ) {
      found.add(work.feedbackId);
    }
    return found;
  }

  Future<String> send({
    bool isUrgent = false,
    Map<String, Object?> fields = const {},
  }) async {
    final String id = randomId();
    await service.send(id, {
      'ownSession': true,
      // The queue goes by it.
      'sentAt': DateTime.utc(
        2026,
        12,
        24,
      ).add(Duration(seconds: sentCount++)).toIso8601String(),
      if (isUrgent) 'urgent': true,
      ...fields,
    });
    return id;
  }

  /// [count] items, each with a session at work on it.
  Future<List<String>> atWork(int count) async {
    final List<String> ids = [for (var at = 0; at < count; at++) await send()];
    expect(await pass(), ids);
    for (final id in ids) {
      await service.call('POST', '/feedback/$id/progress', {
        'step': 'Editing',
        'activity': 'changing',
      });
    }
    return ids;
  }

  Future<String> sessionOn(String id) async =>
      (await service.item(id))['claudeSession'] as String;

  /// What the hook waiting in the session says, every 5 seconds, and is told.
  Future<Map<String, dynamic>> hookAsks(
    String questionId,
    String claudeSession, {
    String header = 'Scope',
  }) async => jsonDecode(
    (await service.call('PUT', '/questions/$questionId', {
      'id': questionId,
      'claudeSession': _fullId(claudeSession),
      'questions': [
        {'question': 'All of them?', 'header': header},
      ],
    })).body,
  ) as Map<String, dynamic>;

  /// The session on [id] opens a dialog. Returns the question's id.
  Future<String> ask(String id) async {
    final String claudeSession = await sessionOn(id);
    final String questionId = randomId();
    steps.put(claudeSession, state: 'blocked', status: 'waiting');
    await service.call('POST', '/feedback/$id/progress', {
      'step': 'Asking you something',
      'activity': 'waiting',
    });
    await hookAsks(questionId, claudeSession);
    return questionId;
  }

  Future<int> answer(String questionId) async =>
      (await service.call('POST', '/questions/$questionId/answer', {
        'id': questionId,
        'answers': {'All of them?': 'Yes'},
      })).statusCode;

  Future<List<ReceivedFeedback>> read() async => [
    for (final item in await service.listed('?status=all'))
      ReceivedFeedback.fromJson(item),
  ];

  Future<FactoryPipeline> factory() async => FactoryPipeline.from(
    feedback: await read(),
    report: FactoryReport(
      memoryTotalGB: 16,
      swapTotalGB: 2,
      diskTotalGB: 460,
      vitalsHistory: [
        MachineReading(
          at: DateTime(2026),
          load: 1,
          memoryUsedGB: 8,
          swapUsedGB: 0,
          freeDiskGB: 100,
        ),
      ],
      isPaused: false,
      holdReason: null,
      warnings: const [],
      load: 1,
      coreCount: 8,
      freeDiskGB: 80,
      gpuPercent: null,
      gpuApps: const [],
      owners: const [],
      bootedSimulators: const [],
      releaseTrain: const ReleaseTrain(usual: Duration(minutes: 3)),
    ),
    queue: const DeployQueue(),
    history: const [],
    agents: const [],
    projects: const [],
    now: DateTime.now(),
  );

  /// The bays in use as the Factory tab, the Dashboard, the Session bays screen
  /// and the session starter each have it: the last by how many it still fills.
  Future<void> expectInUse(int count, {int held = 0}) async {
    expect((await factory()).bayCount, count, reason: 'Factory');
    expect(
      DashboardCircumstances(
        now: DateTime.now(),
        feedback: await read(),
      ).room!.busyBays,
      count,
      reason: 'Dashboard',
    );
    final List<dynamic> stints =
        (await service.served(
              '/bay-stints?since=2020-01-01T00:00:00Z',
            ))['stints']
            as List<dynamic>;
    expect(
      stints.where((stint) => (stint as Map)['endedAt'] == null),
      hasLength(count),
      reason: 'Session bays',
    );
    final List<String> fillers = [for (var at = 0; at < 4; at++) await send()];
    expect(
      await pass(),
      fillers.take((3 - held - count).clamp(0, 3)),
      reason: 'session starter',
    );
  }

  test('at work', () async {
    await atWork(2);
    await expectInUse(2);
  });

  test('a session that asks holds no bay, and waits for the user', () async {
    final List<String> ids = await atWork(3);
    await ask(ids[1]);
    final Map<String, dynamic> asking = await service.item(ids[1]);
    expect(asking['answerWait'], AnswerWait.user.name);
    expect(asking['holdsBay'], isNull);
    expect(asking['canStop'], isTrue);
    expect(asking['hasSessionUnderWay'], isTrue);
    final PipelineCard card = (await factory()).yourCards.single;
    expect(
      [card.feedbackIds, card.bay],
      [
        [ids[1]],
        null,
      ],
    );
    await expectInUse(2);
  });

  test('so does one that asks about one of the items it has', () async {
    final List<String> ids = await atWork(2);
    final String shared = await send();
    await service.call('POST', '/feedback/$shared/start', {
      'claudeSession': await sessionOn(ids[0]),
      'isIsolated': true,
    });
    await ask(ids[0]);
    expect((await service.item(shared))['answerWait'], AnswerWait.user.name);
    expect((await factory()).yourCards.single.feedbackIds, [ids[0], shared]);
    await expectInUse(1);
  });

  test('answered with a bay free, it goes on at once', () async {
    final List<String> ids = await atWork(2);
    final String question = await ask(ids[0]);
    await answer(question);
    expect(await pass(), [ids[0]]);
    expect((await hookAsks(question, await sessionOn(ids[0])))['answers'], {
      'All of them?': 'Yes',
    });
    steps.put(await sessionOn(ids[0]));
    expect((await service.item(ids[0]))['holdsBay'], isTrue);
    expect(steps.resumed, isEmpty);
    await expectInUse(2);
  });

  test(
    'answered with every bay taken, the answer is kept, shown as waiting for '
    'a bay, and delivered once when one frees, a restart in between',
    () async {
      final List<String> ids = await atWork(3);
      final String claudeSession = await sessionOn(ids[0]);
      final String question = await ask(ids[0]);
      final String taker = await send();
      expect(await pass(), [taker]);

      expect(await answer(question), 200);
      expect(await answer(question), 409, reason: 'not to be answered twice');
      expect((await service.served('/questions'))['questions'], isEmpty);
      expect(await pass(), isEmpty);
      expect((await hookAsks(question, claudeSession))['answers'], isNull);
      final Map<String, dynamic> held = await service.item(ids[0]);
      expect(
        [held['status'], held['answerWait'], held['queuePosition']],
        ['waiting', AnswerWait.bay.name, 0],
      );
      expect(held['canStop'], isTrue);
      final PipelineCard card = (await factory())
          .cardsAt(PipelineStage.waiting)
          .single;
      expect(card.detail, 'answered, for a free bay');

      await service.restart();
      expect(await pass(ahead: const Duration(hours: 1)), isEmpty);
      expect((await hookAsks(question, claudeSession))['answers'], isNull);
      service.setClockAhead(Duration.zero);

      await service.call('POST', '/feedback/${ids[1]}/resolve', {
        'resolution': 'Done',
      });
      expect(await pass(), [ids[0]]);
      expect((await hookAsks(question, claudeSession))['answers'], isNotNull);
      steps.put(claudeSession);
      await pass(ahead: const Duration(minutes: 1));
      expect(steps.resumed, isEmpty);
      service.setClockAhead(Duration.zero);
      await expectInUse(3);
    },
  );

  test(
    'a session whose process ended while its answer waited is brought it with '
    'its bay',
    () async {
      final List<String> ids = await atWork(1);
      final String claudeSession = await sessionOn(ids[0]);
      await answer(await ask(ids[0]));
      steps.put(claudeSession, state: 'stopped', status: 'idle');
      expect(await pass(), [ids[0]]);
      expect(steps.resumed, [claudeSession]);
      expect(await pass(), isEmpty);
      await expectInUse(1);
    },
  );

  test('a hook that never comes for the answer keeps the bay until the starter '
      'brings it', () async {
    final List<String> ids = await atWork(1);
    await answer(await ask(ids[0]));
    await pass();
    await pass(ahead: const Duration(minutes: 1));
    expect(steps.resumed, [await sessionOn(ids[0])]);
    service.setClockAhead(Duration.zero);
    await expectInUse(1);
  });

  test('of two answered while none is free, the oldest answer goes first, and '
      'both before new work', () async {
    final List<String> ids = await atWork(3);
    final List<String> questions = [
      for (final id in ids.take(2)) await ask(id),
    ];
    final List<String> takers = [await send(), await send()];
    expect(await pass(), takers);
    await answer(questions[1]);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await answer(questions[0]);
    final String newWork = await send();
    expect(await pass(), isEmpty);
    for (final (index, id) in [ids[1], ids[0], newWork].indexed) {
      expect((await service.item(id))['queuePosition'], index);
    }
    expect((await factory()).bayCount, 3);

    await service.call('POST', '/feedback/${ids[2]}/resolve', {
      'resolution': 'Done',
    });
    expect(await pass(), [ids[1]]);
  });

  test('an answered campaign update goes on beside other work, though none may '
      'start then', () async {
    steps.heads = {'infra': 'i1'};
    final String begun = (await pass()).single;
    final String question = await ask(begun);
    final List<String> mine = await atWork(3);
    await answer(question);
    final Map<String, dynamic> held = await service.item(begun);
    expect(held['answerWait'], AnswerWait.bay.name);
    await service.call('POST', '/feedback/${mine.first}/resolve', {
      'resolution': 'Done.',
    });
    expect(await pass(), [begun], reason: '2 bays are in use, 1 is open');
  });

  test('an answer given in the session itself goes on over the limit, and '
      'nothing starts until the count is back under it', () async {
    final List<String> ids = await atWork(3);
    final String question = await ask(ids[0]);
    await send();
    await pass();
    await service.call('DELETE', '/questions/$question');
    await service.call('POST', '/feedback/${ids[0]}/progress', {
      'step': 'Editing',
      'activity': 'changing',
    });
    expect((await factory()).bayCount, 4);
    await service.call('POST', '/feedback/${ids[1]}/resolve', {
      'resolution': 'Done',
    });
    await expectInUse(3);
  });

  test('nothing starts past a session seen at work that the service takes to '
      'wait', () async {
    final List<String> ids = await atWork(3);
    await ask(ids[0]);
    steps.put(await sessionOn(ids[0]));
    await send();
    expect(await pass(), isEmpty);
  });

  test('shipped, and talked to afterwards', () async {
    final List<String> ids = await atWork(2);
    final String claudeSession = await sessionOn(ids[0]);
    await service.call('POST', '/feedback/${ids[0]}/ship', {
      'apps': ['workouts'],
      'resolution': 'Done',
      'changeSummary': 'Done.',
    });
    steps.put(claudeSession);
    expect((await service.item(ids[0]))['shipment'], isNotNull);
    await expectInUse(1);
  });

  test('stopped', () async {
    final List<String> ids = await atWork(2);
    await service.call('POST', '/feedback/${ids[0]}/stop');
    await pass();
    await expectInUse(1);
  });

  test('an answered session can be stopped while it waits for a bay', () async {
    final List<String> ids = await atWork(3);
    final String question = await ask(ids[0]);
    await send();
    await pass();
    await answer(question);
    await service.call('POST', '/feedback/${ids[0]}/stop');
    await pass();
    final Map<String, dynamic> item = await service.item(ids[0]);
    expect([item['status'], item['answerWait']], ['stopped', null]);
  });

  test('a review holds no bay, and once answered waits for one', () async {
    final String designed = await send(fields: {'designFirst': true});
    expect(await pass(), [designed]);
    final List<String> others = await atWork(2);
    const designs = ['A', 'B', 'C', 'D', 'E'];
    final response = await service.call('POST', '/feedback/$designed/review', {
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
    expect(response.statusCode, 200);
    expect((await factory()).bayCount, 2);
    final String taker = await send();
    expect(await pass(), [taker]);

    final asked = (await service.served('/questions'))['questions'][0];
    await service.call('POST', '/questions/$designed/answer', {
      'id': asked['id'],
      'answers': {'Which?': 'A'},
    });
    expect(await pass(), isEmpty);
    expect((await service.item(designed))['answerWait'], AnswerWait.bay.name);
    await service.call('POST', '/feedback/${others[0]}/resolve', {
      'resolution': 'Done',
    });
    expect(await pass(), [designed]);
    expect((await service.item(designed))['answerWait'], isNull);
    await expectInUse(3);
  });

  test('an urgent item takes a bay held for the train, and stops no session '
      'that asks', () async {
    final List<String> ids = await atWork(3);
    await ask(ids[0]);
    steps.shippingHolds = const [_trainHold];
    final String urgent = await send(isUrgent: true);
    expect(await pass(), [urgent]);
    expect(steps.stopped, isEmpty);
  });

  test('a bay held for the train is kept from what was answered too', () async {
    final List<String> ids = await atWork(3);
    final String question = await ask(ids[0]);
    steps.shippingHolds = const [_trainHold];
    await answer(question);
    expect(await pass(), isEmpty);
    steps.shippingHolds = const [];
    expect(await pass(), [ids[0]]);
  });

  test('a train holds a bay', () async {
    await atWork(1);
    steps.shippingHolds = const [_trainHold];
    await expectInUse(1, held: 1);
  });

  test(
    'a session at a permission prompt holds no bay until that is settled, and '
    'one whose subagent is keeps it',
    () async {
      final List<String> ids = await atWork(2);
      final String claudeSession = await sessionOn(ids[0]);
      final String prompt = randomId();
      steps.put(claudeSession, state: 'blocked', status: 'waiting');
      await hookAsks(prompt, claudeSession, header: 'Permission');
      expect((await service.item(ids[0]))['answerWait'], AnswerWait.user.name);
      expect((await factory()).bayCount, 1);
      await service.call('DELETE', '/questions/$prompt');
      expect((await factory()).bayCount, 2);

      await service.call('PUT', '/questions/$prompt', {
        'id': prompt,
        'claudeSession': _fullId(claudeSession),
        'isOfSubagent': true,
        'questions': [
          {'question': 'Allow this', 'header': 'Permission'},
        ],
      });
      expect((await factory()).bayCount, 2);
    },
  );

  test('the wait for the user and for a bay is no part of a stint', () async {
    final List<String> ids = await atWork(1);
    final String question = await ask(ids[0]);
    await answer(question);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await pass();
    await hookAsks(question, await sessionOn(ids[0]));
    final List<dynamic> stints =
        (await service.served(
              '/bay-stints?since=2020-01-01T00:00:00Z',
            ))['stints']
            as List<dynamic>;
    expect(stints, hasLength(2));
    expect(
      (stints.last as Map)['startedAt'],
      (await service.item(ids[0]))['bayHeldSince'],
    );
  });
}
