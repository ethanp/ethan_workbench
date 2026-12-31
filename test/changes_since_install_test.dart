import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/agents/agent_change_log.dart';
import 'package:workbench/agents/agents_at_work.dart';
import 'package:workbench/agents/deploy_requests.dart';
import 'package:workbench/agents/change_hook_check.dart';
import 'package:workbench/agents/changes_since_install.dart';
import 'package:workbench/agents/open_agent_sessions.dart';
import 'package:workbench/deploy/deploy.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy_run_record.dart';
import 'package:workbench/deploy/deployed_changes.dart';
import 'package:workbench/deploy/earlier_deploys.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/projects/workbench_project.dart';

/// Real files, with the notes the hook keeps, in a temp folder.
void main() {
  late Directory workspace;
  late String claudeFolder;
  late WorkbenchProject books;
  late List<String> logLines;
  late List<ReceivedFeedback> feedback;
  final now = DateTime.now();

  DateTime minutesAgo(int minutes) => now.subtract(Duration(minutes: minutes));

  String write(String relativePath, {required int ago}) {
    final file = File(path.join(books.path, relativePath))
      ..createSync(recursive: true)
      ..writeAsStringSync('// $relativePath')
      ..setLastModifiedSync(minutesAgo(ago));
    return file.path;
  }

  void openSession(String id, {required String status, String? name}) {
    File(path.join(claudeFolder, 'sessions', '$id.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync(
        jsonEncode({
          'pid': id.hashCode,
          'sessionId': id,
          'name': name ?? 'Session $id',
          'status': status,
        }),
      );
  }

  void noteCall(String id, {required int ago, String? editedFile}) {
    File(path.join(claudeFolder, 'agent-work', '$id.jsonl'))
      ..createSync(recursive: true)
      ..writeAsStringSync(
        '${jsonEncode({'startedAt': minutesAgo(ago).millisecondsSinceEpoch, 'endedAt': minutesAgo(ago).millisecondsSinceEpoch, 'file': ?editedFile})}\n',
        mode: FileMode.append,
      );
  }

  DeployRunRecord installed({required int ago}) => DeployRunRecord(
    runId: 'earlier',
    projectId: 'books',
    projectName: 'books',
    platform: DeployPlatform.macos,
    force: false,
    status: DeployJobStatus.succeeded,
    startedAt: minutesAgo(ago),
  );

  Future<DeployedChanges?> read(
    List<DeployRunRecord> earlier, {
    Deploy? deploy,
  }) =>
      ChangesSinceInstall(
        fetchFeedback: () async => feedback,
        agentsAtWork: AgentsAtWork(
          openSessions: OpenAgentSessions(
            claudeFolder: claudeFolder,
            whichAreRunning: (processIds) async => processIds,
          ),
          changeLog: AgentChangeLog(
            folder: path.join(claudeFolder, 'agent-work'),
          ),
          changeHookCheck: ChangeHookCheck(claudeFolder: claudeFolder),
          deployRequests: DeployRequests(),
        ),
      ).read(
        DeployJob(
          jobId: 'job',
          projectId: 'books',
          projectName: 'books',
          platform: DeployPlatform.macos,
          force: false,
          deploy: deploy ?? Deploy.full(platform: DeployPlatform.macos),
          status: DeployJobStatus.queued,
          log: '',
          createdAt: now,
          requestingSessionId: 'shipper',
        ),
        project: books,
        earlierDeploys: EarlierDeploys(runs: earlier),
        listFile: logLines.add,
      );

  setUp(() {
    workspace = Directory(
      Directory.systemTemp
          .createTempSync('changes_since_install_')
          .resolveSymbolicLinksSync(),
    );
    claudeFolder = path.join(workspace.path, 'claude');
    books = WorkbenchProject(
      projectId: 'books',
      name: 'books',
      path: path.join(workspace.path, 'books'),
      platforms: const {DeployPlatform.macos},
    );
    logLines = [];
    feedback = [];
    write('pubspec.yaml', ago: 600);
    File(path.join(books.path, 'pubspec.yaml'))
        .writeAsStringSync('name: books\n');
    File(path.join(books.path, 'pubspec.yaml'))
        .setLastModifiedSync(minutesAgo(600));
  });
  tearDown(() => workspace.deleteSync(recursive: true));

  void git(List<String> arguments) {
    final ProcessResult run = Process.runSync('git', [
      '-c',
      'user.name=Test',
      '-c',
      'user.email=test@example.com',
      ...arguments,
    ], workingDirectory: books.path);
    expect(run.exitCode, 0, reason: '${run.stderr}');
  }

  test('names each committed change by its subject, once', () async {
    openSession('shipper', status: 'busy');
    openSession('other', status: 'idle');
    final String shelf = write('lib/shelf.dart', ago: 30);
    final String cover = write('lib/cover.dart', ago: 30);
    final String shared = write('lib/shared.dart', ago: 30);
    noteCall('shipper', ago: 30, editedFile: shelf);
    noteCall('shipper', ago: 30, editedFile: cover);
    noteCall('shipper', ago: 30, editedFile: shared);
    noteCall('other', ago: 30, editedFile: shared);
    git(['init', '-q']);
    git(['add', 'lib']);
    git(['commit', '-qm', 'Sort the shelf by author']);
    final String draft = write('lib/draft.dart', ago: 10);
    noteCall('other', ago: 10, editedFile: draft);

    final DeployedChanges changes = (await read([installed(ago: 60)]))!;

    expect(
      {
        for (final session in changes.sessions)
          session.sessionId: session.whatChanged,
      },
      {
        'shipper': ['Sort the shelf by author'],
        'other': ['Session other'],
      },
    );
    expect(logLines, contains('  Sort the shelf by author'));
  });

  test('a commit no session made is named too', () async {
    write('lib/landed.dart', ago: 20);
    git(['init', '-q']);
    git(['add', 'lib']);
    git(['commit', '-qm', 'Show the shelf as covers']);

    final DeployedChanges changes = (await read([installed(ago: 60)]))!;

    expect(changes.whatChanged, ['Show the shelf as covers']);
    expect(changes.otherFileCount, 0);
    expect(
      DeployedChanges.fromJson(changes.toJson()).whatChanged,
      changes.whatChanged,
    );
  });

  test(
    'names the sessions behind each file changed since the install',
    () async {
      openSession('shipper', status: 'busy');
      openSession('other', status: 'busy');
      git(['init', '-q']);
      // Before the install, so not new.
      noteCall('other', ago: 90, editedFile: write('lib/old.dart', ago: 90));
      noteCall('shipper', ago: 30, editedFile: write('lib/a.dart', ago: 30));
      noteCall('shipper', ago: 29, editedFile: write('lib/b.dart', ago: 20));
      // Another session changed the same file later, by a command.
      noteCall('other', ago: 20);
      noteCall('gone', ago: 10, editedFile: write('lib/c.dart', ago: 10));
      write('lib/by_hand.dart', ago: 5);
      // Not part of what is built.
      noteCall('other', ago: 4, editedFile: write('test/a_test.dart', ago: 4));

      final DeployedChanges changes = (await read([installed(ago: 60)]))!;

      expect(
        {
          for (final session in changes.sessions)
            session.whatChangedAndDoubt: session.fileCount,
        },
        {
          'Session shipper': 2,
          'Session other (uncommitted edits)': 1,
          'A closed session': 1,
        },
      );
      expect(changes.otherFileCount, 1);
      expect(logLines, contains('    lib/by_hand.dart'));
      expect(logLines, isNot(contains('    lib/old.dart')));
      expect(
        DeployedChanges.fromJson(
          jsonDecode(jsonEncode(changes.toJson())) as Map<String, dynamic>,
        ).toJson(),
        changes.toJson(),
      );
    },
  );

  test('tags only work that is neither committed nor asked for', () async {
    openSession('committed', status: 'busy');
    openSession('idle', status: 'idle');
    openSession('editing', status: 'busy');
    git(['init', '-q']);
    noteCall('committed', ago: 30, editedFile: write('lib/a.dart', ago: 30));
    git(['add', 'lib']);
    git(['commit', '-qm', 'Sort the shelf by author']);
    noteCall('idle', ago: 20, editedFile: write('lib/b.dart', ago: 20));
    noteCall('editing', ago: 10, editedFile: write('lib/c.dart', ago: 10));

    final DeployedChanges changes = (await read([installed(ago: 60)]))!;

    expect(
      {
        for (final session in changes.sessions)
          session.sessionId: session.hadUncommittedEdits,
      },
      {'committed': false, 'idle': false, 'editing': true},
    );
  });

  test('a feedback session is named by its item', () async {
    openSession('fixing', status: 'busy', name: 'Feedback 9d062b42');
    noteCall('fixing', ago: 10, editedFile: write('lib/a.dart', ago: 10));
    feedback = [
      ReceivedFeedback.fromJson({
        'id': '9d062b42-0000-0000-0000-000000000000',
        'app': 'books',
        'platform': 'macOS',
        'screen': 'Shelf',
        'sentAt': now.toUtc().toIso8601String(),
        'hasScreenshot': false,
        'message': 'the shelf is out of order',
        'status': 'waiting',
        'summary': 'The shelf should sort by author.',
      }),
    ];

    final DeployedChanges changes = (await read([installed(ago: 60)]))!;

    expect(changes.whatChanged, ['The shelf should sort by author.']);
  });

  test('is unknown for the first install', () async {
    write('lib/a.dart', ago: 5);
    expect(await read([]), isNull);
  });

  test('Install again holds what the build before it held', () async {
    write('lib/edited_after_that_build.dart', ago: 5);
    const built = DeployedChanges(sessions: [], otherFileCount: 7);
    final DeployedChanges? changes = await read(
      [
        DeployRunRecord(
          runId: 'built',
          projectId: 'books',
          projectName: 'books',
          platform: DeployPlatform.macos,
          force: false,
          status: DeployJobStatus.failed,
          startedAt: minutesAgo(20),
          stageDurations: const {'building': Duration(minutes: 1)},
          changes: built,
        ),
      ],
      deploy: Deploy.retryingInstall(
        platform: DeployPlatform.macos,
        force: false,
      ),
    );
    expect(changes?.otherFileCount, 7);
  });
}
