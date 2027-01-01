import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';
import 'package:workbench/factory/bay_hold.dart';
import 'package:workbench/factory/factory_hold.dart';
import 'package:workbench/session_starter/claude_session.dart';
import 'package:workbench/session_starter/session_starter.dart';

import '../support/fake_starter_steps.dart';
import '../support/feedback_service_process.dart';

late FeedbackServiceProcess service;
late SlotSteps steps;

String newId() => const Uuid().v4();

/// Claude Code whose started sessions work until they are stopped.
class SlotSteps extends FakeStarterSteps {
  final Map<String, ClaudeSession> sessions = {};
  var _count = 0;

  ClaudeSession _session(String id, String state) => ClaudeSession(
    id: id,
    sessionId: '$id-0000',
    name: 'Feedback $id',
    state: state,
    status: state == 'working' ? 'busy' : 'idle',
    startedAt: _count,
  );

  @override
  Future<({String? claudeSession, bool isIsolated})> startSession(
    feedback,
  ) async {
    final claudeSession = 'session${++_count}';
    started.add(feedback.id);
    sessions[claudeSession] = _session(claudeSession, 'working');
    return (claudeSession: claudeSession, isIsolated: true);
  }

  @override
  Future<List<ClaudeSession>> claudeSessions() async => [...sessions.values];

  @override
  Future<void> stopSession(String claudeSession) async {
    await super.stopSession(claudeSession);
    sessions[claudeSession] = _session(claudeSession, 'stopped');
  }

  @override
  Future<void> resumeSession(ClaudeSession session, String prompt) async {
    await super.resumeSession(session, prompt);
    sessions[session.id] = _session(session.id, 'working');
  }
}

Future<List<StartedWork>> startAll() async {
  final starter = SessionStarter(
    feedbackService: service.client,
    steps: steps,
    log: (_) {},
  );
  final List<StartedWork> found = [];
  for (
    var work = await starter.startNext();
    work != null;
    work = await starter.startNext()
  ) {
    found.add(work);
  }
  return found;
}

Future<String> send(String message, {bool isUrgent = false}) async {
  final id = newId();
  await service.send(id, {
    'message': message,
    if (isUrgent) 'urgent': true,
    // So that none is offered to a session already at work.
    'ownSession': true,
  });
  return id;
}

/// The session on [id] has [done] of three steps done.
Future<void> report(String id, {int done = 0, String? activity}) async {
  await service.call('POST', '/feedback/$id/progress', {
    'step': 'Working',
    'activity': ?activity,
  });
  await service.call('POST', '/feedback/$id/plan', {
    'steps': [
      {'title': 'Read'},
      {'title': 'Change'},
      {'title': 'Check'},
    ],
    'done': done,
  });
}

Future<String> statusOf(String id) async =>
    (await service.item(id))['status'] as String;

/// Three items in the three bays, with [done] steps done.
Future<List<String>> fillBays(List<int> done) async {
  final List<String> ids = [];
  for (var place = 0; place < done.length; place++) {
    ids.add(await send('Item $place'));
    await startAll();
    await report(ids.last, done: done[place]);
  }
  return ids;
}

void main() {
  setUp(() async {
    service = await FeedbackServiceProcess.start();
    steps = SlotSteps();
  });
  tearDown(() => service.stop());

  test('new feedback waits while every bay is held', () async {
    await fillBays([0, 0, 0]);
    final waiting = await send('Fourth');
    expect(await startAll(), isEmpty);
    expect(await statusOf(waiting), 'waiting');
    expect(steps.stopped, isEmpty);
    expect(steps.sessions.length, FactoryHold.workingFeedbackSessionLimit);
  });

  test('what the factory ships keeps the next bay to free up from new work, '
      'and stops no session', () async {
    steps.shippingHolds = const [
      BayHold(BayHoldCause.releaseTrain, 'the release train'),
    ];
    await fillBays([0, 0]);
    final waiting = await send('Third');
    expect(await startAll(), isEmpty);
    expect(await statusOf(waiting), 'waiting');
    expect(steps.stopped, isEmpty);

    steps.shippingHolds = const [];
    expect((await startAll()).single.feedbackId, waiting);
  });

  test('an urgent item takes a bay kept for what the factory ships, without '
      'stopping a session', () async {
    steps.shippingHolds = const [
      BayHold(BayHoldCause.releaseTrain, 'the release train'),
      BayHold(BayHoldCause.deployQueue, 'the Books deploy'),
    ];
    await fillBays([0]);
    final urgent = await send('Factory is slow', isUrgent: true);
    expect((await startAll()).single.feedbackId, urgent);
    expect(steps.stopped, isEmpty);
  });

  test('an urgent item stops the session least far along, which goes on first '
      'once a bay is free', () async {
    final ids = await fillBays([2, 1, 2]);
    final older = await send('Sent before the urgent one');
    final urgent = await send('Factory is slow', isUrgent: true);

    final found = await startAll();

    expect(found.map((work) => work.feedbackId), [urgent]);
    expect(steps.stopped, ['session2']);
    final bumped = await service.item(ids[1]);
    expect(
      [bumped['status'], bumped['bumpedSession'], bumped['bumpedFor']],
      ['waiting', 'session2', urgent],
    );
    expect(bumped['holdsBay'], isNull);
    expect((await service.item(older))['queuePosition'], 1);

    await service.call('POST', '/feedback/${ids[0]}/resolve', {
      'resolution': 'Done',
    });
    steps.sessions['session1'] = const ClaudeSession(
      id: 'session1',
      state: 'stopped',
    );
    final next = await startAll();

    expect(next.map((work) => work.feedbackId), [ids[1]]);
    expect(steps.resumed, ['session2']);
    expect(steps.prompts.single, contains(ids[1]));
    final resumed = await service.item(ids[1]);
    expect(
      [resumed['status'], resumed['claudeSession']],
      ['working', 'session2'],
    );
    expect(
      (resumed['progress'] as Map)['plan'],
      hasLength(3),
      reason: 'its plan carries over',
    );
    expect(await statusOf(older), 'waiting');
  });

  test('a session that only waits or ships is stopped last', () async {
    final ids = await fillBays([0, 2, 3]);
    await report(ids[0], activity: 'shipping');
    await send('Now', isUrgent: true);
    await startAll();
    expect(steps.stopped, ['session2']);
  });

  test('urgent items do not stop each other', () async {
    for (var place = 0; place < 3; place++) {
      await report(await send('Urgent $place', isUrgent: true));
      await startAll();
    }
    final fourth = await send('Urgent too', isUrgent: true);
    expect(await startAll(), isEmpty);
    expect(steps.stopped, isEmpty);
    expect(await statusOf(fourth), 'waiting');
  });

  test('an item marked urgent while it waits takes a bay', () async {
    await fillBays([1, 1, 0]);
    final waiting = await send('Fourth');
    await startAll();
    await service.call('POST', '/feedback/$waiting/urgent', {'urgent': true});
    expect((await startAll()).map((work) => work.feedbackId), [waiting]);
    expect(steps.stopped, ['session3']);
    expect((await service.item(waiting))['urgent'], isTrue);
  });

  test('a held factory stops no session', () async {
    await fillBays([0, 0, 0]);
    await send('Now', isUrgent: true);
    steps.held = 'The factory is paused.';
    expect(await startAll(), isEmpty);
    expect(steps.stopped, isEmpty);
  });

  test('a session that would not stop keeps its items', () async {
    final ids = await fillBays([0, 1, 1]);
    steps.stopFailure = Exception('still running');
    await send('Now', isUrgent: true);
    expect(await startAll(), isEmpty);
    final kept = await service.item(ids[0]);
    expect([kept['status'], kept['claudeSession']], ['working', 'session1']);
  });
}
