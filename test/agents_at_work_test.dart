import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/agents/agent_change_log.dart';
import 'package:workbench/agents/agent_work.dart';
import 'package:workbench/agents/agents_at_work.dart';
import 'package:workbench/agents/change_hook_check.dart';
import 'package:workbench/agents/open_agent_sessions.dart';

/// Real git repos and the files Claude Code and the hook write, in a temp
/// folder.
void main() {
  late Directory workspace;
  late String repo;
  late String claudeFolder;
  late AgentsAtWork agentsAtWork;
  final now = DateTime.now();

  void git(List<String> arguments) {
    final ProcessResult result = Process.runSync('git', [
      '-c',
      'user.name=Test',
      '-c',
      'user.email=test@example.com',
      ...arguments,
    ], workingDirectory: repo);
    expect(result.exitCode, 0, reason: '${result.stderr}');
  }

  /// Process ids above 900 are not running.
  void openSession(String sessionId, int processId, {String status = 'busy'}) {
    File(path.join(claudeFolder, 'sessions', '$processId.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync(
        jsonEncode({
          'pid': processId,
          'sessionId': sessionId,
          'name': 'Session $sessionId',
          'status': status,
        }),
      );
  }

  void noteToolCall(
    String sessionId, {
    required Duration startedAgo,
    required Duration endedAgo,
    String? editedFile,
  }) {
    File(path.join(claudeFolder, 'agent-work', '$sessionId.jsonl'))
      ..createSync(recursive: true)
      ..writeAsStringSync(
        '${jsonEncode({'startedAt': now.subtract(startedAgo).millisecondsSinceEpoch, 'endedAt': now.subtract(endedAgo).millisecondsSinceEpoch, 'file': ?editedFile})}\n',
        mode: FileMode.append,
      );
  }

  String writeFile(String relativePath, {required Duration ago}) {
    final file = File(path.join(repo, relativePath))
      ..createSync(recursive: true)
      ..writeAsStringSync('content at $ago')
      ..setLastModifiedSync(now.subtract(ago));
    return file.path;
  }

  Future<Map<String, List<String>>> filesBySession() async => {
    for (final agent in (await agentsAtWork.read([repo])).agents)
      if (agent.changedFiles.isNotEmpty)
        agent.sessionId: [
          for (final file in agent.changedFiles)
            path.relative(file, from: repo),
        ],
  };

  setUp(() {
    workspace = Directory(
      Directory.systemTemp
          .createTempSync('agents_at_work_')
          .resolveSymbolicLinksSync(),
    );
    repo = path.join(workspace.path, 'books');
    claudeFolder = path.join(workspace.path, 'claude');
    Directory(repo).createSync();
    git(['init', '-q']);
    writeFile('lib/committed.dart', ago: const Duration(days: 1));
    git(['add', '.']);
    git(['commit', '-qm', 'Initial']);
    agentsAtWork = AgentsAtWork(
      openSessions: OpenAgentSessions(
        claudeFolder: claudeFolder,
        whichAreRunning: (processIds) async =>
            processIds.where((processId) => processId < 900).toSet(),
      ),
      changeLog: AgentChangeLog(folder: path.join(claudeFolder, 'agent-work')),
      changeHookCheck: ChangeHookCheck(claudeFolder: claudeFolder),
    );
  });
  tearDown(() => workspace.deleteSync(recursive: true));

  test('a file belongs to every session that edited it', () async {
    openSession('a', 1);
    openSession('b', 2);
    final String file = writeFile(
      'lib/name with é.dart',
      ago: const Duration(minutes: 1),
    );
    for (final (sessionId, minutes) in [('a', 5), ('b', 1)]) {
      noteToolCall(
        sessionId,
        startedAgo: Duration(minutes: minutes),
        endedAgo: Duration(minutes: minutes),
        editedFile: file,
      );
    }

    expect(await filesBySession(), {
      'a': ['lib/name with é.dart'],
      'b': ['lib/name with é.dart'],
    });
  });

  test('a file a command wrote belongs to the shortest command around that '
      'moment', () async {
    openSession('testing', 1);
    openSession('scripting', 2);
    writeFile('lib/scripted.dart', ago: const Duration(minutes: 3));
    noteToolCall(
      'testing',
      startedAgo: const Duration(minutes: 6),
      endedAgo: const Duration(minutes: 1),
    );
    noteToolCall(
      'scripting',
      startedAgo: const Duration(minutes: 3, seconds: 1),
      endedAgo: const Duration(minutes: 2, seconds: 59),
    );

    expect(await filesBySession(), {
      'scripting': ['lib/scripted.dart'],
    });
  });

  test('an edit is not credited to a command another session had '
      'running', () async {
    openSession('testing', 1);
    openSession('editing', 2);
    final String file = writeFile(
      'lib/edited.dart',
      ago: const Duration(minutes: 3),
    );
    noteToolCall(
      'testing',
      startedAgo: const Duration(minutes: 3, seconds: 1),
      endedAgo: const Duration(minutes: 2),
    );
    noteToolCall(
      'editing',
      startedAgo: const Duration(minutes: 3),
      endedAgo: const Duration(minutes: 3),
      editedFile: file,
    );

    expect(await filesBySession(), {
      'editing': ['lib/edited.dart'],
    });
  });

  test('an edit that was committed no longer counts when someone else changes '
      'the file', () async {
    openSession('committed', 1);
    openSession('later', 2);
    final String file = writeFile(
      'lib/committed.dart',
      ago: const Duration(minutes: 5),
    );
    noteToolCall(
      'committed',
      startedAgo: const Duration(minutes: 5),
      endedAgo: const Duration(minutes: 5),
      editedFile: file,
    );
    git(['commit', '-qam', 'Done']);
    expect(await filesBySession(), isEmpty);

    writeFile('lib/committed.dart', ago: Duration.zero);
    noteToolCall(
      'later',
      startedAgo: Duration.zero,
      endedAgo: const Duration(seconds: -2),
      editedFile: file,
    );
    expect(await filesBySession(), {
      'later': ['lib/committed.dart'],
    });
  });

  test('says who works, who waits and who is finished, and drops closed '
      'sessions', () async {
    openSession('finished', 1, status: 'idle');
    openSession('asking', 2, status: 'idle');
    openSession('working', 3);
    openSession('closed', 901);
    File(path.join(claudeFolder, 'open-questions', 'asking.question-1'))
        .createSync(recursive: true);
    for (final sessionId in ['finished', 'asking', 'working', 'closed']) {
      noteToolCall(
        sessionId,
        startedAgo: const Duration(minutes: 1),
        endedAgo: const Duration(minutes: 1),
        editedFile: writeFile(
          'lib/$sessionId.dart',
          ago: const Duration(minutes: 1),
        ),
      );
    }

    final List<AgentWork> agents = (await agentsAtWork.read([repo])).agents;
    expect(
      {for (final agent in agents) agent.sessionId: agent.state},
      {
        'working': AgentState.working,
        'asking': AgentState.waitingForAnswer,
        'finished': AgentState.finished,
      },
    );
    expect(agents.first.state, AgentState.working);
    expect(
      agents.unfinishedIn(repo).map((agent) => agent.sessionId),
      unorderedEquals(['working', 'asking']),
    );
    expect(agents.unfinishedIn('${repo}_other'), isEmpty);
  });

  test('lists a session that changed nothing, and tells it from one nothing '
      'was ever noted of', () async {
    openSession('reading', 1);
    openSession('unrecorded', 2);
    noteToolCall(
      'reading',
      startedAgo: const Duration(minutes: 1),
      endedAgo: const Duration(minutes: 1),
    );

    final List<AgentWork> agents = (await agentsAtWork.read([repo])).agents;
    expect(
      {for (final agent in agents) agent.sessionId: agent.changesCaption},
      {
        'reading': 'no uncommitted changes',
        'unrecorded': 'no changes recorded',
      },
    );
    expect(agents.unfinishedIn(repo), isEmpty);
    expect(
      AgentWork.fromJson(
        jsonDecode(jsonEncode(agents.last.toJson())) as Map<String, dynamic>,
      ).isRecorded,
      isFalse,
    );
  });

  test('says when changes are not being recorded, and why', () async {
    Future<String?> problemWith(Map<String, Object?>? settings) {
      final settingsFile = File(path.join(claudeFolder, 'settings.json'));
      if (settings != null) {
        settingsFile
          ..createSync(recursive: true)
          ..writeAsStringSync(jsonEncode(settings));
      }
      return ChangeHookCheck(claudeFolder: claudeFolder)
          .reasonChangesAreNotRecorded();
    }

    Map<String, Object?> hooksRunning(String command) => {
      'hooks': {
        for (final event in ['PostToolUse', 'PostToolUseFailure'])
          event: [
            {
              'hooks': [
                {'type': 'command', 'command': command},
              ],
            },
          ],
      },
    };
    final String working =
        '/opt/homebrew/bin/node '
        '${path.absolute('agent_work/record_change_hook.mjs')}';

    expect(await problemWith(null), contains('could not be read'));
    expect(await problemWith({}), contains('is not in'));
    expect(
      await problemWith(hooksRunning('/gone/record_change_hook.mjs')),
      contains('fails when it runs'),
    );
    expect(
      await problemWith({...hooksRunning(working), 'disableAllHooks': true}),
      contains('turned off'),
    );
    expect(await problemWith(hooksRunning(working)), isNull);
  }, skip: !File('/opt/homebrew/bin/node').existsSync());

  test('the hook notes edits and commands, and no command text', () async {
    Future<void> hookHears(Map<String, Object?> event) async {
      final Process hook = await Process.start(
        '/opt/homebrew/bin/node',
        ['agent_work/record_change_hook.mjs'],
        environment: {'HOME': workspace.path},
      );
      hook.stdin.write(jsonEncode({'session_id': 'a', 'cwd': repo, ...event}));
      await hook.stdin.close();
      expect(await hook.exitCode, 0);
    }

    await hookHears({
      'tool_name': 'Edit',
      'tool_input': {'file_path': '$repo/lib/a.dart'},
      'duration_ms': 12,
    });
    await hookHears({
      'tool_name': 'Bash',
      'tool_input': {'command': 'echo secret-word > b'},
      'duration_ms': 4000,
    });

    final String logFolder = path.join(workspace.path, '.claude', 'agent-work');
    final List<AgentToolCall> toolCalls = await AgentChangeLog(
      folder: logFolder,
    ).toolCallsOf('a');
    expect(toolCalls.map((toolCall) => toolCall.editedFile), [
      '$repo/lib/a.dart',
      null,
    ]);
    expect(toolCalls.last.length, const Duration(seconds: 4));
    expect(
      File(path.join(logFolder, 'a.jsonl')).readAsStringSync(),
      isNot(contains('secret-word')),
    );
  }, skip: !File('/opt/homebrew/bin/node').existsSync());
}
