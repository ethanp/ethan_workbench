import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/agents/agent_change_log.dart';
import 'package:workbench/agents/open_agent_sessions.dart';
import 'package:workbench/feedback/feedback_status.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/feedback_service/feedback_service_client.dart';
import 'package:workbench/hand_over/held_checkout.dart';
import 'package:workbench/hand_over/held_checkout_reader.dart';
import 'package:workbench/hand_over/hand_over.dart';
import 'package:workbench/release_train/feedback_copies.dart';
import 'package:workbench/release_train/release_train_runner.dart';
import 'package:workbench/release_train/train_queue.dart';

import '../support/feedback_service_process.dart';
import '../support/git_workspace.dart';

const _me = 'aaaaaaaa-0000-4000-8000-000000000000';
const _other = 'bbbbbbbb-0000-4000-8000-000000000000';

late GitWorkspace workspace;
late FeedbackServiceProcess service;
late Directory notes;
late List<String> said;

HandOver handOver({
  FeedbackServiceClient? feedbackService,
  void Function(String line)? writeLine,
}) => HandOver(
  FeedbackCopies(workspace.root),
  feedbackService: feedbackService ?? service.client,
  changeLog: AgentChangeLog(folder: notes.path),
  writeLine: writeLine ?? said.add,
);

String inMain(String file) => workspace.at('Flutter/app/$file');

/// Notes [session] editing [file] as it is now.
void noteEdit(String session, String file) {
  final int now = DateTime.now().millisecondsSinceEpoch;
  File(path.join(notes.path, '$session.jsonl')).writeAsStringSync(
    '${jsonEncode({'startedAt': now - 2000, 'endedAt': now + 1000, 'file': inMain(file)})}\n',
    mode: FileMode.append,
  );
}

void edit(String file, String text, {String? by = _me}) {
  workspace.write('Flutter/app/$file', text);
  if (by != null) noteEdit(by, file);
}

String pending() => workspace.git('Flutter/app', ['status', '--porcelain']);

String branches() =>
    workspace.git('Flutter/app', ['branch', '--list', 'handover/*']);

Matcher refusedSaying(String words) => throwsA(
  isA<CannotHandOver>().having(
    (refusal) => refusal.message,
    'message',
    contains(words),
  ),
);

void main() {
  setUp(() async {
    workspace = GitWorkspace()
      ..repo('Flutter/app', {
        'pubspec.yaml': 'name: app\n',
        'ios/Runner': 'runner\n',
        'lib/a.txt': 'one\n',
        'lib/gone.txt': 'going\n',
        'run.sh': 'echo\n',
      });
    service = await FeedbackServiceProcess.start();
    notes = Directory.systemTemp.createTempSync('agent_work_');
    said = [];
  });
  tearDown(() async {
    await service.stop();
    workspace.delete();
    notes.deleteSync(recursive: true);
  });

  test(
    'the named changes leave main, wait as built, and land by the train',
    () async {
      edit('lib/a.txt', 'two\n');
      edit('lib/new/b.txt', 'added\n');
      edit('run.sh', 'echo hello\n');
      Process.runSync('chmod', ['+x', inMain('run.sh')]);
      File(inMain('lib/gone.txt')).deleteSync();
      edit('lib/someone_elses.txt', 'half done\n', by: _other);

      await handOver().handOver(
        [
          inMain('lib/a.txt'),
          inMain('lib/new/b.txt'),
          inMain('run.sh'),
          inMain('lib/gone.txt'),
        ],
        summary: 'Say two.',
        sessionId: _me,
      );

      // Only the other session's file is still pending.
      expect(pending(), '?? lib/someone_elses.txt');
      expect(File(inMain('lib/a.txt')).readAsStringSync(), 'one\n');
      expect(File(inMain('lib/gone.txt')).existsSync(), isTrue);
      expect(File(inMain('lib/new/b.txt')).existsSync(), isFalse);
      final Map<String, dynamic> item = (await service.listed()).single;
      expect(item['status'], 'working');
      expect(item['holdsBay'], isNull);
      expect(item['claudeSession'], isNull);
      expect(item['changeSummary'], isNull);
      expect(item['shipment']['changeSummary'], 'Say two.');
      expect(item['shipment']['apps'], ['app']);
      expect(item['shipment']['id'], isNotEmpty);
      expect((await service.served('/next'))['feedback'], isNull);
      // The apps read an item that no session ever had.
      expect(ReceivedFeedback.fromJson(item).status, FeedbackStatus.shipping);
      expect(branches(), contains('handover/'));

      final outcome = await ReleaseTrainRunner(
        FeedbackCopies(workspace.root),
        runCheck: (check, folder, {progressFile, onFailedBeforeRerun}) async =>
            null,
        resolveDependencies: (folder) async => true,
        formatDartFiles: (folder, files) async {},
        deploy: (appId, platform) async => null,
        fileFlakyTests: (tests) async {},
        fileFailedSuite: ({
          required heading,
          required app,
          required message,
        }) async {},
        holdReason: () async => null,
        urgentFeedbackIds: () async => const {},
        writeLine: said.add,
      ).ship(item['id'] as String);

      expect(outcome.isLanded, isTrue, reason: outcome.message);
      expect(File(inMain('lib/a.txt')).readAsStringSync(), 'two\n');
      expect(File(inMain('lib/new/b.txt')).readAsStringSync(), 'added\n');
      expect(File(inMain('lib/gone.txt')).existsSync(), isFalse);
      expect(File(inMain('run.sh')).statSync().mode & 0x40, isNot(0));
      expect(branches(), isEmpty);
    },
  );

  group('leaves main as it was and files nothing', () {
    /// [status] as trimmed: git leads an unstaged change with a space.
    Future<void> expectUntouched(String status) async {
      expect(pending(), status);
      expect(await service.listed(), isEmpty);
      expect(branches(), isEmpty);
    }

    test('for a file another session edited too', () async {
      edit('lib/a.txt', 'theirs\n', by: _other);
      edit('lib/a.txt', 'theirs and mine\n');

      await expectLater(
        handOver().handOver(
          [inMain('lib/a.txt')],
          summary: 'Mine.',
          sessionId: _me,
        ),
        refusedSaying('session bbbbbbbb wrote to it too'),
      );
      await expectUntouched('M lib/a.txt');
    });

    test(
      'while a note of what another session changed cannot be read',
      () async {
        edit('lib/a.txt', 'mine\n');
        File(path.join(notes.path, '$_other.jsonl'))
            .writeAsStringSync('{"startedAt":"noon"}\n');

        await expectLater(
          handOver().handOver(
            [inMain('lib/a.txt')],
            summary: 'Mine.',
            sessionId: _me,
          ),
          refusedSaying('cannot tell whether session bbbbbbbb wrote to it too'),
        );
        await expectUntouched('M lib/a.txt');
      },
    );

    test('for a change nothing shows the session made', () async {
      edit('lib/a.txt', 'whose\n', by: null);

      await expectLater(
        handOver().handOver(
          [inMain('lib/a.txt')],
          summary: 'Mine.',
          sessionId: _me,
        ),
        refusedSaying('cannot tell that you made its latest change'),
      );
      await expectUntouched('M lib/a.txt');
    });

    test('for a file with no uncommitted changes, or a folder', () async {
      edit('lib/a.txt', 'two\n');
      for (final name in ['run.sh', 'lib']) {
        await expectLater(
          handOver().handOver([inMain(name)], summary: 'Mine.', sessionId: _me),
          refusedSaying('no uncommitted changes'),
        );
      }
      await expectUntouched('M lib/a.txt');
    });

    test('when the service cannot take a hand-over', () async {
      edit('lib/a.txt', 'two\n');
      final older = FeedbackServiceClient(
        urls: ['http://service'],
        password: 'password',
        httpClient: MockClient(
          (request) async => request.url.path == '/health'
              ? http.Response('{}', 200)
              : http.Response('{"error": "Not found"}', 404),
        ),
      );

      await expectLater(
        handOver(feedbackService: older)
            .handOver([inMain('lib/a.txt')], summary: 'Mine.', sessionId: _me),
        throwsA(isA<FeedbackServiceFailure>()),
      );
      await expectUntouched('M lib/a.txt');
    });
  });

  test('a file that changes during the hand-over stays in main', () async {
    edit('lib/a.txt', 'two\n');

    await handOver(
      writeLine: (line) {
        if (line.startsWith('Filed')) edit('lib/a.txt', 'three\n');
        said.add(line);
      },
    ).handOver([inMain('lib/a.txt')], summary: 'Two.', sessionId: _me);

    expect(File(inMain('lib/a.txt')).readAsStringSync(), 'three\n');
    expect(said.last, contains('Left in place'));
  });

  test(
    'a queued item held by pending files is read with who wrote them',
    () async {
      final copies = FeedbackCopies(workspace.root);
      const id = 'cccccccc-0000-4000-8000-000000000000';
      final String copy = await copies.make(id);
      final String copied = path.relative(
        path.join(copy, 'Flutter/app'),
        from: workspace.root,
      );
      workspace.write('$copied/lib/a.txt', 'theirs\n');
      workspace.commit(copied, 'mine');
      TrainQueue(copies.root).save(
        QueuedRider(
          name: path.basename(copy),
          apps: const [],
          heads: {
            'Flutter/app': RiderCommits(
              base: workspace.git('Flutter/app', ['rev-parse', 'HEAD']),
              head: workspace.git(copied, ['rev-parse', 'HEAD']),
            ),
          },
          queuedAt: '2026-12-31T18:00:00.000Z',
        ),
      );
      final reader = HeldCheckoutReader(
        copies,
        openSessions: OpenAgentSessions(claudeFolder: notes.path),
        changeLog: AgentChangeLog(folder: notes.path),
      );
      expect(await reader.read(), isEmpty);

      edit('lib/a.txt', 'two\n');
      edit('lib/with_it.txt', 'added\n');
      edit('lib/by_a_command.txt', 'who knows\n', by: null);

      final HeldCheckout held = (await reader.read()).single;
      expect(held.repo, 'Flutter/app');
      expect(held.waitingItemCount, 1);
      expect(held.waitingSince, DateTime.utc(2026, 12, 31, 18));
      expect(
        [
          for (final file in held.files)
            (file.file, file.writer, file.blocksTrain),
        ],
        [
          ('lib/a.txt', 'closed session aaaaaaaa', true),
          ('lib/with_it.txt', 'closed session aaaaaaaa', false),
        ],
      );

      File(path.join(notes.path, '$_me.jsonl')).deleteSync();
      expect((await reader.read()).single.files.single.writer, isNull);
    },
  );

  test('the user hands over whoever wrote the files', () async {
    edit('lib/a.txt', 'theirs\n', by: _other);

    await handOver().handOver(
      [inMain('lib/a.txt')],
      summary: 'Theirs.',
      sessionId: null,
    );

    expect(pending(), isEmpty);
    expect(branches(), contains('handover/'));
  });
}
