import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/commit/checkout_working_tree.dart';
import 'package:workbench/commit/uncommitted_changes.dart';
import 'package:workbench/agents/agent_change_log.dart';
import 'package:workbench/agents/agent_note.dart';
import 'package:workbench/agents/agent_progress.dart';
import 'package:workbench/agents/agent_work.dart';
import 'package:workbench/agents/agents_at_work.dart';
import 'package:workbench/agents/deploy_holds.dart';
import 'package:workbench/agents/deploy_requests.dart';
import 'package:workbench/agents/change_hook_check.dart';
import 'package:workbench/agents/open_agent_sessions.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/projects/workbench_project.dart';
import 'package:workbench/session_hooks/change_record_hook.dart';

/// Real git repos and the files Claude Code and the hook write, in a temp
/// folder.
void main() {
  late Directory workspace;
  late String repo;
  late String claudeFolder;
  late AgentsAtWork agentsAtWork;
  late DeployRequests deployRequests;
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
    deployRequests = DeployRequests();
    agentsAtWork = AgentsAtWork(
      openSessions: OpenAgentSessions(
        claudeFolder: claudeFolder,
        whichAreRunning: (processIds) async =>
            processIds.where((processId) => processId < 900).toSet(),
      ),
      changeLog: AgentChangeLog(folder: path.join(claudeFolder, 'agent-work')),
      changeHookCheck: ChangeHookCheck(claudeFolder: claudeFolder),
      deployRequests: deployRequests,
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

  group('a session that asked to deploy', () {
    late String ownFile;
    late String othersFile;
    Future<String?> waitOf(String sessionId) async =>
        (await agentsAtWork.read([repo])).agents
            .waitOf(sessionId, builtFolders: [repo])
            ?.caption;
    void edit(String sessionId, String file, {required Duration ago}) =>
        noteToolCall(
          sessionId,
          startedAgo: ago,
          endedAgo: ago,
          editedFile: file,
        );
    DeployRequests asking(Duration ago) =>
        DeployRequests(now: () => now.subtract(ago));

    setUp(() {
      openSession('a', 1);
      openSession('b', 2);
      ownFile = writeFile('lib/a.dart', ago: const Duration(minutes: 9));
      othersFile = writeFile('lib/b.dart', ago: const Duration(minutes: 9));
      edit('a', ownFile, ago: const Duration(minutes: 9));
      edit('b', othersFile, ago: const Duration(minutes: 9));
    });

    void useRequests(DeployRequests requests) => agentsAtWork = AgentsAtWork(
      openSessions: agentsAtWork.openSessions,
      changeLog: agentsAtWork.changeLog,
      changeHookCheck: agentsAtWork.changeHookCheck,
      deployRequests: requests,
    );

    test('is not waited for, though its turn goes on', () async {
      expect(await waitOf('a'), 'Waits for “Session b”');
      expect(await waitOf('b'), 'Waits for “Session a”');
      await deployRequests.note('b', builtFolders: [repo]);
      expect(await waitOf('a'), isNull);
      expect(await waitOf('b'), 'Waits for “Session a”');
    });

    test('is waited for again once it changes the app further', () async {
      useRequests(asking(const Duration(minutes: 5)));
      await agentsAtWork.deployRequests.note('b', builtFolders: [repo]);
      expect(await waitOf('a'), isNull);
      edit('b', othersFile, ago: const Duration(minutes: 1));
      expect(await waitOf('a'), 'Waits for “Session b”');
    });

    test('is still waited for in what that deploy does not build', () async {
      await deployRequests.note('b', builtFolders: ['$repo/other_app']);
      expect(await waitOf('a'), 'Waits for “Session b”');
    });

    test('is remembered after a restart', () async {
      final file = File(path.join(workspace.path, 'deploy_requests.json'));
      await DeployRequests(file: () async => file).note('b');
      useRequests(DeployRequests(file: () async => file));
      expect(await waitOf('a'), isNull);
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
    // Stands for the hook: the real one compiles, which its own tests spare.
    final script = File(path.join(workspace.path, 'record-change-hook.sh'))
      ..writeAsStringSync(
        '#!/bin/sh\nmkdir -p "\$HOME/.claude/agent-work" && '
        'cat > "\$HOME/.claude/agent-work/trial.jsonl"\n',
      );
    final String working = '/bin/sh ${script.path}';

    expect(await problemWith(null), contains('could not be read'));
    expect(await problemWith({}), contains('is not in'));
    expect(
      await problemWith(hooksRunning('/gone/record-change-hook.sh')),
      contains('fails when it runs'),
    );
    expect(
      await problemWith({...hooksRunning(working), 'disableAllHooks': true}),
      contains('turned off'),
    );
    expect(await problemWith(hooksRunning(script.path)), contains('fails'));
    Process.runSync('chmod', ['+x', script.path]);
    expect(await problemWith(hooksRunning(working)), isNull);
  });

  Future<void> hookHears(Map<String, Object?> event) =>
      ChangeRecordHook(
        folder: path.join(workspace.path, '.claude', 'agent-work'),
      ).note(
        jsonDecode(jsonEncode({'session_id': 'a', 'cwd': repo, ...event}))
            as Map<String, dynamic>,
      );

  test('the hook notes edits and commands, and no command text', () async {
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
    final List<AgentToolCall> toolCalls = (await AgentChangeLog(
      folder: logFolder,
    ).notesOf('a')).toolCalls;
    expect(toolCalls.map((toolCall) => toolCall.editedFile), [
      '$repo/lib/a.dart',
      null,
    ]);
    expect(toolCalls.last.length, const Duration(seconds: 4));
    expect(
      File(path.join(logFolder, 'a.jsonl')).readAsStringSync(),
      isNot(contains('secret-word')),
    );
  });

  group('how far a session is', () {
    late AgentChangeLog hookLog;
    Future<void> ran(
      String command, {
      String output = '',
      String? description,
      bool hasFailed = false,
    }) => hookHears({
      'hook_event_name': hasFailed ? 'PostToolUseFailure' : 'PostToolUse',
      'tool_name': 'Bash',
      'tool_input': {'command': command, 'description': ?description},
      if (hasFailed) 'error': output else 'tool_response': {'stdout': output},
    });
    Future<void> showedChecklist(String steps, {String? subagent}) =>
        hookHears({
          'hook_event_name': 'PostToolUse',
          'tool_name': 'mcp__hearthbot__update_progress_checklist',
          'tool_input': {'text': steps},
          'agent_id': ?subagent,
        });
    Future<AgentProgress> progress({DateTime? lastChangeBeganAt}) async =>
        (await hookLog.notesOf('a'))
            .progress(lastChangeBeganAt: lastChangeBeganAt);

    setUp(
      () => hookLog = AgentChangeLog(
        folder: path.join(workspace.path, '.claude', 'agent-work'),
      ),
    );

    test('is what its commands proved, and only that', () async {
      await ran(
        'cd books && flutter test',
        description: 'Run every test',
        output: '00:01 +2: All tests passed!\n00:09 +41: All tests passed!',
      );
      final DateTime afterTests = DateTime.now();
      AgentProgress shown = await progress();
      expect(shown.lastStep, 'Run every test');
      expect(shown.testRun?.caption, '41 tests passed');
      expect(
        (await progress(lastChangeBeganAt: afterTests)).testRun?.caption,
        'Tests passed before the last change',
      );
      expect(shown.committedAt, isNull);

      // None of these shows that it worked.
      await ran('echo "git commit"');
      await ran('git commit -m Done | tail -1');
      await ran('git commit -m Done', hasFailed: true);
      await ran('workbench deploy books', output: 'j1\tbooks\tmacos\tqueued');
      await ran('flutter test | head -3', output: '00:01 +1: loading');
      shown = await progress();
      expect(shown.committedAt, isNull);
      expect(shown.installs, isEmpty);
      expect(shown.testRun?.passed, isTrue);

      await ran('git add . && git commit -m "Add shelves" && git push');
      await ran(
        'workbench deploy books --macos --wait',
        output: 'j1\tbooks\tmacos\tqueued\nj1\tbuilding\nj1\tsucceeded',
      );
      await ran(
        'flutter test',
        output: '00:09 +40 -1: Some tests failed.',
        hasFailed: true,
      );
      shown = AgentProgress.fromJson(
        jsonDecode(jsonEncode((await progress()).toJson()))
            as Map<String, dynamic>,
      );
      expect(shown.proven.map((fact) => fact.caption), [
        'Tests failed',
        'Committed',
        'books installed on the Mac',
      ]);
      expect(
        File(path.join(hookLog.folder, 'a.jsonl')).readAsStringSync(),
        isNot(contains('Add shelves')),
      );
    });

    test('follows the checklist it shows', () async {
      await showedChecklist('Add shelves\n\n✓ Read it\n✱ Build it\n○ Test it');
      final DateTime? readAt = (await progress()).plan.first.doneAt;
      expect(readAt, isNotNull);
      await showedChecklist('Look around\n\n✱ Its own step', subagent: 'b');
      await showedChecklist('Add shelves\n\n✓ Read it\n✓ Build it\n✱ Test it');
      final AgentProgress shown = await progress();
      expect(
        shown.planCaption(isFinished: false),
        '2 of 3 done · Now: Test it',
      );
      expect(shown.plan.first.doneAt, readAt);
      expect(shown.planBeganAt, readAt);
      // A plan changes no file, so it must not be credited with one.
      expect((await hookLog.notesOf('a')).toolCalls, isEmpty);

      await showedChecklist('Next job\n\n○ Plan it');
      expect((await progress()).planBeganAt!.isAfter(readAt!), isTrue);
    });

    test('takes no plan from a report to the feedback service, which keeps '
        'it', () async {
      await hookHears({
        'hook_event_name': 'PostToolUse',
        'tool_name': 'mcp__feedback__report_plan',
        'tool_input': {
          'steps': [
            'Read it',
            {'title': 'Fix it', 'item': '47f9f7fd'},
          ],
          'done': 1,
        },
      });
      expect(await hookLog.sessionIds(), isEmpty);
    });

    test('every kind of note the hook writes reads back as it was', () async {
      await hookHears({
        'tool_name': 'Edit',
        'tool_input': {'file_path': '$repo/lib/a.dart'},
        'duration_ms': 12,
      });
      await ran(
        'flutter test && git commit -m Done && workbench deploy books --wait',
        description: 'Test, commit and install',
        output:
            '00:09 +41: All tests passed!\n'
            'j1\tbooks\tios\tqueued\nj1\tsucceeded',
      );
      await showedChecklist('Add shelves\n\n✓ Read it\n✱ Build it');

      final List<String> lines = File(path.join(hookLog.folder, 'a.jsonl'))
          .readAsLinesSync();
      final List<Map<String, dynamic>> written = [
        for (final line in lines) jsonDecode(line) as Map<String, dynamic>,
      ];
      expect(written.map((note) => note.keys), [
        ['startedAt', 'endedAt', 'file'],
        ['startedAt', 'endedAt'],
        ['at', 'step', 'tests', 'hasCommitted', 'installs'],
        ['at', 'plan'],
      ]);
      expect(written.map((note) => AgentNote.fromJson(note).toJson()), written);

      final AgentNotes read = await hookLog.notesOf('a');
      expect(read.toolCalls.first.editedFile, '$repo/lib/a.dart');
      final AgentEvidence shown = read.evidence.first;
      expect(shown.step, 'Test, commit and install');
      expect(shown.testRun?.passed, isTrue);
      expect(shown.testRun?.count, 41);
      expect(shown.testRun?.beganAt, read.toolCalls.last.startedAt);
      expect(shown.hasCommitted, isTrue);
      expect(shown.installs.single.projectName, 'books');
      expect(shown.installs.single.onPhone, isTrue);
      expect(
        read.evidence.last.plan?.map((step) => (step.title, step.isDone)),
        [('Read it', true), ('Build it', false)],
      );
    });
  });

  group('a note that cannot be read', () {
    // As session 2150a856 wrote it on January 2, 2027.
    const badPlan =
        '{"at":1798871000000,"plan":[{"title":{"title":"Start updates","item":"47f9f7fd"},"isDone":false}]}\n';
    const badChange = '{"startedAt":"noon","endedAt":1798871000000}\n';

    void noteLine(String sessionId, String line) =>
        File(path.join(claudeFolder, 'agent-work', '$sessionId.jsonl'))
          ..createSync(recursive: true)
          ..writeAsStringSync(line, mode: FileMode.append);

    void editFile(String sessionId, String relativePath) => noteToolCall(
      sessionId,
      startedAgo: const Duration(minutes: 1),
      endedAgo: const Duration(minutes: 1),
      editedFile: writeFile(relativePath, ago: const Duration(minutes: 1)),
    );

    /// A hook in place, as holds need one.
    Future<AgentWait?> holdOn(String sessionId) {
      final hook = File(path.join(workspace.path, 'record-change-hook.sh'))
        ..writeAsStringSync(
          '#!/bin/sh\nmkdir -p "\$HOME/.claude/agent-work"\n'
          'cat > "\$HOME/.claude/agent-work/trial.jsonl"\n',
        );
      Process.runSync('chmod', ['+x', hook.path]);
      final groups = [
        {
          'hooks': [
            {'type': 'command', 'command': hook.path},
          ],
        },
      ];
      File(path.join(claudeFolder, 'settings.json')).writeAsStringSync(
        jsonEncode({
          'hooks': {'PostToolUse': groups, 'PostToolUseFailure': groups},
        }),
      );
      File(path.join(repo, 'pubspec.yaml')).writeAsStringSync('name: books\n');
      return DeployHolds(agentsAtWork: agentsAtWork).holdOn(
        sessionId,
        WorkbenchProject(
          projectId: 'books',
          name: 'books',
          path: repo,
          platforms: {DeployPlatform.macos},
        ),
      );
    }

    setUp(() {
      openSession('a', 1);
      openSession('b', 2);
    });

    test('of how far a session is hides no change, and is named', () async {
      noteLine('a', badPlan);
      editFile('a', 'lib/a.dart');
      editFile('b', 'lib/b.dart');
      noteLine('a', '{"at":1798871000001,"hasCommitted":true}\n');

      expect(await filesBySession(), {
        'a': ['lib/a.dart'],
        'b': ['lib/b.dart'],
      });
      final OpenAgents open = OpenAgents.fromJson(
        jsonDecode(jsonEncode((await agentsAtWork.read([repo])).toJson()))
            as Map<String, dynamic>,
      );
      expect(open.agents.first.progress.committedAt, isNotNull);
      final IncompleteNotes notes = open.incompleteNotes.single;
      expect(notes.sessionId, 'a');
      expect((notes.lacksChanges, notes.lacksProgress), (false, true));
      expect((await holdOn('b'))?.blockers.single.name, 'Session a');
      expect((await holdOn('a'))?.blockers.single.name, 'Session b');
    });

    test('of a change leaves it open who is done, unless someone is known not '
        'to be', () async {
      noteLine('a', badChange);
      await expectLater(
        holdOn('b'),
        throwsA(
          isA<CannotTellWhoIsUnfinished>().having(
            (problem) => problem.reason,
            'reason',
            contains('“Session a” changed cannot be read'),
          ),
        ),
      );
      // Its own notes are no reason for it to wait.
      expect(await holdOn('a'), isNull);

      openSession('c', 3);
      editFile('c', 'lib/c.dart');
      expect((await holdOn('b'))?.blockers.single.name, 'Session c');

      openSession('a', 1, status: 'idle');
      openSession('c', 3, status: 'idle');
      expect(await holdOn('b'), isNull);
    });

    test('is not one the hook is still writing', () async {
      editFile('a', 'lib/a.dart');
      noteLine('a', '{"startedAt":17988');
      final OpenAgents open = await agentsAtWork.read([repo]);
      expect(open.incompleteNotes, isEmpty);
      expect(open.agents.first.changedFiles, hasLength(1));
    });
  });

  test('an edit after the tests makes them old, also once committed', () async {
    openSession('a', 1);
    final String file = writeFile(
      'lib/a.dart',
      ago: const Duration(minutes: 1),
    );
    Future<bool> testsAreCurrent() async =>
        (await agentsAtWork.read([repo]))
            .agents
            .single
            .progress
            .testRun!
            .isSinceLastChange;
    File(path.join(claudeFolder, 'agent-work', 'a.jsonl'))
      ..createSync(recursive: true)
      ..writeAsStringSync(
        '${jsonEncode({
          'at': now.subtract(const Duration(minutes: 4)).millisecondsSinceEpoch,
          'tests': {'passed': true, 'beganAt': now.subtract(const Duration(minutes: 5)).millisecondsSinceEpoch},
        })}\n',
      );
    expect(await testsAreCurrent(), isTrue);
    noteToolCall(
      'a',
      startedAgo: const Duration(minutes: 1),
      endedAgo: const Duration(minutes: 1),
      editedFile: file,
    );
    expect(await testsAreCurrent(), isFalse);
    git(['add', '.']);
    git(['commit', '-qm', 'Done']);
    expect(await testsAreCurrent(), isFalse);
  });

  test('a feedback session changed what differs in its own copy', () async {
    File(path.join(claudeFolder, 'sessions', '1.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync(
        jsonEncode({
          'pid': 1,
          'sessionId': 'a',
          'name': 'Feedback 0000abcd',
          'status': 'busy',
        }),
      );
    // A plan an earlier hook noted, which the service has had updates to since.
    File(path.join(claudeFolder, 'agent-work', 'a.jsonl'))
      ..createSync(recursive: true)
      ..writeAsStringSync(
        '{"at":1798871000000,"plan":[{"title":"Read it","isDone":false}]}\n',
      );
    final String copy = path.join(
      workspace.path,
      '.feedback_copies',
      '0000abcd',
      'books',
    );
    git(['worktree', 'add', '-q', '--detach', copy]);
    void inCopy(String relativePath, String content) =>
        File(path.join(copy, relativePath))
          ..createSync(recursive: true)
          ..writeAsStringSync(content);
    inCopy('lib/committed_in_copy.dart', 'one\ntwo\n');
    for (final arguments in [
      ['add', '.'],
      ['commit', '-qm', 'In the copy'],
    ]) {
      final ProcessResult result = Process.runSync('git', [
        '-c',
        'user.name=Test',
        '-c',
        'user.email=test@example.com',
        ...arguments,
      ], workingDirectory: copy);
      expect(result.exitCode, 0, reason: '${result.stderr}');
    }
    inCopy('lib/committed.dart', 'rewritten\n');
    inCopy('lib/untracked.dart', 'new\n');
    // What main gains meanwhile is not the session's.
    writeFile('lib/landed_by_others.dart', ago: const Duration(minutes: 1));
    git(['add', '.']);
    git(['commit', '-qm', 'Others']);

    final AgentWork agent = (await agentsAtWork.read([
      repo,
    ], withDiffs: true)).agents.single;
    expect(agent.progress.plan, isEmpty);
    final SessionRepoDiff repoDiff = agent.repoDiffs.single;
    expect(repoDiff.isInCopy, isTrue);
    expect(
      {for (final file in repoDiff.files) file.path: (file.added, file.isNew)},
      {
        'lib/committed.dart': (1, false),
        'lib/committed_in_copy.dart': (2, true),
        'lib/untracked.dart': (1, true),
      },
    );
    // Deploys build the checkouts, so work in a copy holds none back.
    expect(agent.changedFiles, isEmpty);
    final UncommittedChanges changes = await CheckoutSessionDiff(
      repoDiff: repoDiff,
    ).readChanges();
    expect(
      [for (final file in changes.files) file.path],
      [for (final file in repoDiff.files) file.path],
    );
  });
}
