import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:workbench/agents/agent_work.dart';
import 'package:workbench/cli/agent_commands.dart';
import 'package:workbench/cli/workbench_daemon_client.dart';
import 'package:workbench/cli/workbench_package.dart';

void main() {
  late List<String> lines;
  late List<Uri> asked;
  setUp(() {
    lines = [];
    asked = [];
  });

  AgentWork agent(String sessionId, AgentState state) => AgentWork(
    sessionId: sessionId,
    name: 'Session $sessionId',
    state: state,
    changedFiles: const ['/code/books/lib/a.dart'],
  );

  /// Each request gets the next of [answers]; the last one repeats.
  AgentCommands commands(
    List<List<AgentWork>> answers, {
    String? recordingProblem,
    List<IncompleteNotes> incompleteNotes = const [],
  }) => AgentCommands(
    daemonClient: WorkbenchDaemonClient(
      workbenchPackage: WorkbenchPackage(Directory('/checkout')),
      httpClient: MockClient((request) async {
        final List<AgentWork> answer =
            answers[asked.length.clamp(0, answers.length - 1)];
        asked.add(request.url);
        return http.Response(
          jsonEncode(
            OpenAgents(
              agents: answer,
              recordingProblem: recordingProblem,
              incompleteNotes: incompleteNotes,
            ).toJson(),
          ),
          200,
        );
      }),
    ),
    writeLine: lines.add,
    ownSessionId: 'own',
    pollInterval: Duration.zero,
  );

  test('--wait returns once every other session has finished', () async {
    await commands([
      [agent('own', AgentState.working), agent('a', AgentState.working)],
      [
        agent('own', AgentState.working),
        agent('a', AgentState.waitingForAnswer),
      ],
      [agent('own', AgentState.working), agent('a', AgentState.finished)],
    ]).run(['books', '--wait']);

    expect(asked, hasLength(3));
    expect(asked.first.queryParameters, {
      'projectId': 'books',
      'waiting': 'true',
    });
    expect(lines, [
      'waiting for Session a (working)',
      'waiting for Session a (waiting for an answer)',
      'no other session is changing books',
    ]);
  });

  test('lists each session, its state and its files', () async {
    await commands([
      [agent('own', AgentState.working), agent('a', AgentState.finished)],
    ]).run([]);

    expect(lines, [
      'Session own (this session): working, 1 file [own]',
      '  /code/books/lib/a.dart',
      'Session a: finished, 1 file [a]',
      '  /code/books/lib/a.dart',
    ]);
  });

  test('--wait gives up instead of saying all are done when changes are not '
      'recorded', () async {
    await expectLater(
      commands([[]], recordingProblem: 'The hook fails.').run(['--wait']),
      throwsA(
        isA<CommandFailure>().having(
          (failure) => failure.message,
          'message',
          contains('The hook fails.'),
        ),
      ),
    );
    expect(lines, isEmpty);
  });

  IncompleteNotes notes({
    bool lacksChanges = false,
    bool lacksProgress = false,
  }) => IncompleteNotes(
    sessionId: 'bad',
    sessionName: 'Feedback 2150a856',
    state: AgentState.working,
    lacksChanges: lacksChanges,
    lacksProgress: lacksProgress,
  );

  test('names a session whose notes cannot all be read, also when it changed '
      'nothing in the project', () async {
    await commands(
      [[]],
      incompleteNotes: [notes(lacksProgress: true)],
    ).run(['books']);
    expect(lines, [
      allOf(contains('how far “Feedback 2150a856” is'), endsWith('[bad]')),
      'no open session has uncommitted changes in books',
    ]);
  });

  test('--wait gives up only over a note of a change, not one of '
      'progress', () async {
    await commands(
      [[]],
      incompleteNotes: [notes(lacksProgress: true)],
    ).run(['--wait']);
    expect(lines, ['no other session is changing any repo']);
    await expectLater(
      commands(
        [[]],
        incompleteNotes: [notes(lacksChanges: true)],
      ).run(['--wait']),
      throwsA(isA<CommandFailure>()),
    );
  });

  test('refuses an unknown flag instead of ignoring it', () async {
    await expectLater(
      commands([[]]).run(['books', '--wiat']),
      throwsA(isA<CommandFailure>()),
    );
    expect(asked, isEmpty);
  });
}
