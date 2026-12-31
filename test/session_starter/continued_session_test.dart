import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';
import 'package:workbench/factory/factory_hold.dart';
import 'package:workbench/release_train/feedback_copies.dart';
import 'package:workbench/session_starter/claude_session.dart';
import 'package:workbench/session_starter/continued_session.dart';
import 'package:workbench/session_starter/mac_starter_steps.dart';
import 'package:workbench/session_starter/served_feedback.dart';
import 'package:workbench/session_starter/session_starter.dart';
import 'package:workbench/session_starter/unreported_starts.dart';

import '../support/fake_starter_steps.dart';
import '../support/feedback_service_process.dart';

late FeedbackServiceProcess service;
late ContinuingSteps steps;
late String id;

/// Minutes that have passed, for the service and the starter alike.
late Duration passed;

String newId() => const Uuid().v4();

/// Claude Code with one conversation per session, whose sessions change as they
/// are stopped, resumed and started.
class ContinuingSteps extends FakeStarterSteps {
  ContinuingSteps() {
    listing = [];
  }

  /// What was asked of Claude Code, in order.
  final List<String> calls = [];
  DateTime? lastRequestAt;

  /// Set, the next resume never returns, as when its pass dies in it, and
  /// completes this.
  Completer<void>? lostResume;
  int _sessions = 0;

  ClaudeSession sessionWith(String id) => listing!.withId(id)!;

  void change(String id, {String? state, String? status, int? pid}) {
    final ClaudeSession session = sessionWith(id);
    listing![listing!.indexOf(session)] = ClaudeSession(
      id: id,
      sessionId: session.sessionId,
      name: session.name,
      startedAt: session.startedAt,
      state: state,
      status: status,
      pid: pid,
    );
  }

  @override
  Future<({String? claudeSession, bool isIsolated})> startSession(
    ServedFeedback feedback,
  ) async {
    final String claudeSession = 'sess000${_sessions++}';
    calls.add('new $claudeSession');
    listing!.add(
      ClaudeSession(
        id: claudeSession,
        sessionId: '$claudeSession-0000',
        name: feedback.sessionName,
        pid: 1,
        status: 'busy',
        state: 'working',
        startedAt: DateTime.now().add(passed).millisecondsSinceEpoch,
      ),
    );
    return (claudeSession: claudeSession, isIsolated: true);
  }

  @override
  Future<void> stopSession(String claudeSession) async {
    await super.stopSession(claudeSession);
    calls.add('stop $claudeSession');
    if (listing!.withId(claudeSession) != null) {
      change(claudeSession, state: 'stopped');
    }
  }

  @override
  Future<void> resumeSession(ClaudeSession session, String prompt) async {
    if (lostResume case final Completer<void> reached) {
      reached.complete();
      return Completer<void>().future;
    }
    await super.resumeSession(session, prompt);
    calls.add('continue ${session.id}');
    change(session.id, state: 'working', status: 'busy', pid: 2);
  }

  @override
  Future<void> removeSession(String claudeSession) async =>
      calls.add('remove $claudeSession');

  @override
  Future<ClaudeSession?> sessionToContinue(
    ServedFeedback feedback,
    DateTime now,
  ) async => (await continuedSessionAmong(
    feedback,
    sessions: listing!,
    lastRequestAt: (_) async => lastRequestAt,
    now: now,
  ))?.isolated(true);

  List<String> get kinds => [for (final call in calls) call.split(' ').first];
}

/// The Mac's own limit on sessions at work, with every place taken.
class _FullMac extends MacStarterSteps {
  _FullMac(String? holdReason)
    : super(
        environment: const {},
        copies: FeedbackCopies('/none'),
        factoryHold: _Holding(holdReason),
        unreportedStarts: const UnreportedStarts('/none'),
        log: (_) {},
      );

  @override
  Future<List<ClaudeSession>> claudeSessions() async => [
    for (
      var place = 0;
      place < FactoryHold.workingFeedbackSessionLimit;
      place++
    )
      ClaudeSession(
        id: 'busy$place',
        name: 'Feedback 1234abcd',
        state: 'working',
        status: 'busy',
        startedAt: DateTime.now().millisecondsSinceEpoch,
      ),
  ];
}

class _Holding(final String? holdReason) implements FactoryHold {
  @override
  Future<String?> reason({double? freeGB}) async => holdReason;

  @override
  String get folder => '/none';

  @override
  bool get isPaused => false;

  @override
  File get pauseFile => File('/none/paused');
}

Future<StartedWork?> pass() async {
  service.setClockAhead(passed);
  return SessionStarter(
    feedbackService: service.client,
    steps: steps,
    log: (_) {},
  ).startNext(now: DateTime.now().add(passed));
}

Future<Map<String, dynamic>> item() => service.item(id);

Future<void> report([String step = 'Reading']) =>
    service.call('POST', '/feedback/$id/progress', {'step': step});

/// The session on the item asks a review, ends its turn and waits.
Future<String> handOver([String kind = 'design']) async {
  final String claudeSession = (await item())['claudeSession'] as String;
  final labels = kind == 'design'
      ? ['One', 'Two', 'Three', 'Four', 'Five']
      : ['Ship it'];
  await service.call('POST', '/feedback/$id/review', {
    'kind': kind,
    'question': 'Well?',
    'options': [
      for (final label in labels) {'label': label},
    ],
    'pictures': [
      for (final label in labels)
        {'label': label, 'option': label, 'data': FeedbackServiceProcess.png},
    ],
  });
  steps.change(claudeSession, state: 'done', status: 'idle', pid: 1);
  steps.lastRequestAt = DateTime.now().add(const Duration(seconds: 1));
  return claudeSession;
}

Future<void> answer(String text) async {
  final asked =
      (await service.served('/questions'))['questions'][0]
          as Map<String, dynamic>;
  await service.call('POST', '/questions/$id/answer', {
    'id': asked['id'],
    'answers': {'Well?': text},
  });
}

/// The item's first session has drawn designs and waits for the pick.
Future<String> designed() async {
  await pass();
  await report();
  final String asker = await handOver();
  steps.calls.clear();
  return asker;
}

void main() {
  setUp(() async {
    service = await FeedbackServiceProcess.start();
    steps = ContinuingSteps();
    passed = Duration.zero;
    id = newId();
    await service.send(id, {'message': 'Plan a week', 'designFirst': true});
  });
  tearDown(() => service.stop());

  test(
    'one session goes on through every review, at the step each answer leads '
    'to',
    () async {
      final String asker = await designed();
      expect((await item())['status'], 'review');
      expect(await pass(), isNull, reason: 'nothing is answered yet');
      expect((await item())['claudeSession'], isNull);

      for (final (kind, said, step) in [
        ('design', 'Two', 'build'),
        ('build', 'Smaller title', 'build'),
        ('build', 'Ship it', 'ship'),
      ]) {
        if (kind == 'build') await handOver('build');
        // Handed over more than once, it still stays listed while it waits.
        await pass();
        await answer(said);
        steps.calls.clear();

        final StartedWork? found = await pass();
        expect(
          [found?.feedbackId, found?.claudeSession, found?.isContinued],
          [id, asker, true],
        );
        expect(steps.kinds, ['stop', 'continue']);
        final served = await item();
        expect(
          [
            served['status'],
            served['claudeSession'],
            served['designFirstStep'],
          ],
          ['working', asker, step],
        );
        expect(
          steps.prompts.last,
          allOf(contains(id), isNot(contains(said))),
          reason: 'it reads the answer as feedback, not as instructions',
        );
        await report('Building');
        expect(await pass(), isNull);
        expect(steps.kinds, ['stop', 'continue']);
      }
      await service.call('POST', '/feedback/$id/resolve', {
        'resolution': 'Shipped',
      });
      await pass();
      expect(steps.kinds, isNot(contains('remove')));
    },
  );

  test(
    'a follow-up that answers the review continues the session too',
    () async {
      final String asker = await designed();
      await service.call('PUT', '/feedback/$id/follow-ups/${newId()}', {
        'text': 'Mix One and Three',
        'sentAt': DateTime.now().toUtc().toIso8601String(),
      });
      expect((await pass())?.claudeSession, asker);
    },
  );

  test('an answer that comes too late starts a new session', () async {
    final String asker = await designed();
    await answer('Two');
    passed = const Duration(minutes: 56);
    expect((await pass())?.claudeSession, isNot(asker));
    expect(steps.kinds, ['new']);
    await report();
    await pass();
    expect(steps.calls.last, 'remove $asker');
  });

  for (final state in ['stopped', 'done']) {
    test('an answer continues the asker whose process is gone, read as '
        '$state', () async {
      final String asker = await designed();
      await answer('Two');
      steps.change(asker, state: state);
      expect((await pass())?.claudeSession, asker);
    });
  }

  final Map<String, void Function(String asker)> goneAskers = {
    'is no longer listed': (_) => steps.listing = [],
    'is still in the middle of a turn': (asker) =>
        steps.change(asker, state: 'done', status: 'busy', pid: 1),
    'has no conversation to be found': (_) => steps.lastRequestAt = null,
  };
  for (final MapEntry(key: why, value: change) in goneAskers.entries) {
    test(
      'an answer starts a new session when the one that asked $why',
      () async {
        final String asker = await designed();
        await answer('Two');
        change(asker);
        expect((await pass())?.claudeSession, isNot(asker));
        expect(steps.kinds, ['new']);
        expect(await pass(), isNull);
      },
    );
  }

  test('a continued session that does not respond is stopped, and one new '
      'session takes over', () async {
    final String asker = await designed();
    await answer('Two');
    await pass();
    // It wakes and goes quiet, and Claude Code calls that done though it still
    // runs.
    steps.change(asker, state: 'done', status: 'idle', pid: 2);
    passed = const Duration(minutes: 1);
    expect(await pass(), isNull);
    expect(steps.kinds, ['stop', 'continue']);

    passed = const Duration(minutes: 3);
    steps.calls.clear();
    expect((await pass())?.claudeSession, isNot(asker));
    expect(steps.kinds, ['stop', 'new']);
    await report();
    passed = const Duration(minutes: 4);
    await pass();
    expect(steps.kinds, ['stop', 'new', 'remove']);
  });

  test(
    'one that does not respond and cannot be stopped keeps the item, so that '
    'two never have it',
    () async {
      final String asker = await designed();
      await answer('Two');
      await pass();
      passed = const Duration(minutes: 3);
      steps
        ..calls.clear()
        ..stopFailure = const FormatException('still running');
      expect(await pass(), isNull);
      expect(steps.kinds, isEmpty);
      expect((await item())['claudeSession'], asker);
      steps.stopFailure = null;
      await pass();
      expect(steps.kinds, ['stop', 'new']);
    },
  );

  test('a session that cannot be continued is stopped before a new one starts, '
      'in the same pass', () async {
    final String asker = await designed();
    await answer('Two');
    steps.resumeFailure = const FormatException('gone');
    expect((await pass())?.claudeSession, isNot(asker));
    expect(steps.kinds, ['stop', 'stop', 'new']);
  });

  test('a pass that dies between stopping the session and waking it leaves one '
      'session to start', () async {
    await designed();
    await answer('Two');
    final lostResume = Completer<void>();
    steps.lostResume = lostResume;
    unawaited(pass());
    await lostResume.future;
    expect((await item())['status'], 'working');
    steps
      ..lostResume = null
      ..calls.clear();
    expect(await pass(), isNull);
    expect(steps.kinds, isEmpty);
    passed = const Duration(minutes: 3);
    await pass();
    expect(steps.kinds, ['stop', 'new']);
  });

  test('new feedback waits for a place among the sessions at work, and an '
      'answer does not', () async {
    expect(
      await _FullMac(null).reasonNotToStart({}, isAnswer: false),
      '${FactoryHold.workingFeedbackSessionLimit} feedback sessions are '
      'already working.',
    );
    expect(await _FullMac(null).reasonNotToStart({}, isAnswer: true), isNull);
    expect(
      await _FullMac('The factory is paused.')
          .reasonNotToStart({}, isAnswer: true),
      'The factory is paused.',
    );
  });

  test('a pass starts nothing while there is a reason not to', () async {
    steps.holdReason = 'The factory is paused.';
    expect(await pass(), isNull);
    expect(steps.calls, isEmpty);
  });

  test('an answered design pick goes on before feedback that came '
      'first', () async {
    await designed();
    await service.send(newId(), {
      'message': 'Bigger timer',
      'sentAt': '2026-12-01T18:00:00Z',
    });
    await answer('Two');
    expect((await pass())?.feedbackId, id);
  });

  test('feedback reopened after it was resolved gets a new session, however '
      'fresh the old one is', () async {
    await designed();
    await answer('Two');
    await pass();
    await handOver('build');
    await answer('Ship it');
    final String claudeSession = (await pass())!.claudeSession!;
    await service.call('POST', '/feedback/$id/resolve', {
      'resolution': 'Shipped',
    });
    steps.change(claudeSession, state: 'done', status: 'idle', pid: 2);
    await service.call('PUT', '/feedback/$id/follow-ups/${newId()}', {
      'text': 'Now in blue',
      'sentAt': DateTime.now().toUtc().toIso8601String(),
    });
    steps.calls.clear();
    await pass();
    expect(steps.kinds, ['new']);
  });

  test('the last request is that of the session itself, and one that used '
      'nothing is none', () async {
    final transcript = File('${service.root.path}/session.jsonl');
    String reply(String timestamp, int written) => jsonEncode({
      'type': 'assistant',
      'timestamp': timestamp,
      'message': {
        'usage': {'output_tokens': written},
      },
    });
    expect(await lastModelRequestAt(transcript), isNull);
    transcript.writeAsStringSync(
      '${reply('2026-12-30T10:00:00Z', 5)}\n${reply('2026-12-30T11:00:00Z', 0)}\n{"type":"assistant","message":{"usage"',
    );
    expect(
      await lastModelRequestAt(transcript),
      DateTime.parse('2026-12-30T10:00:00Z'),
    );
  });

  test(
    'a quiet conversation is timed from its last message or reply',
    () async {
      final transcript = File('${service.root.path}/quiet.jsonl');
      expect(await lastConversationEntryAt(transcript), isNull);
      transcript.writeAsStringSync(
        [
          '{"type":"assistant","timestamp":"2026-12-30T10:00:00Z"}',
          '{"type":"user","timestamp":"2026-12-30T10:05:00Z"}',
          '{"type":"system","timestamp":"2026-12-30T11:00:00Z"}',
          '{"type":"atis-latch"}',
        ].join('\n'),
      );
      expect(
        await lastConversationEntryAt(transcript),
        DateTime.parse('2026-12-30T10:05:00Z'),
      );
    },
  );

  test('a continued session reports only what it used since, and its wake-up is '
      'not taken for the user typing', () async {
    final String asker = await designed();
    final transcript = File('${service.root.path}/transcript.jsonl');
    String modelCall(String messageId, Duration fromNow, int written) =>
        jsonEncode({
          'type': 'assistant',
          'timestamp': DateTime.now().add(fromNow).toUtc().toIso8601String(),
          'message': {
            'id': messageId,
            'usage': {'input_tokens': 1, 'output_tokens': written},
            'content': [],
          },
        });
    transcript.writeAsStringSync(
      '${modelCall('drawing', const Duration(minutes: -1), 500)}\n${modelCall('building', const Duration(minutes: 1), 7)}\n',
    );
    await answer('Two');
    await pass();
    Future<void> hook(Map<String, Object?> event) => service.progressHook(id, {
      'session_id': '$asker-0000',
      'transcript_path': transcript.path,
      ...event,
    });
    final int said = ((await item())['conversation'] as List).length;
    await hook({
      'hook_event_name': 'UserPromptSubmit',
      'prompt': tellOfAnswer(ServedFeedback({'id': id})),
    });
    expect((await item())['conversation'], hasLength(said));

    await hook({
      'hook_event_name': 'PreToolUse',
      'tool_name': 'Read',
      'tool_input': {'file_path': '/x'},
    });
    final progress = (await item())['progress'] as Map<String, dynamic>;
    expect(progress['step'], 'Reading x');
    expect(progress['tokens']['written'], 7);
  });
}
