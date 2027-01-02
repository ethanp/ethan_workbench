import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing/e_screen_fixture.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/agents/agent_work.dart';
import 'package:workbench/commit/commit_all_dialog.dart';
import 'package:workbench/commit/commit_message_writer.dart';
import 'package:workbench/commit/git_working_tree.dart';
import 'package:workbench/commit/repo_working_tree.dart';

import 'support/working_tree_samples.dart';

/// Set to write a picture of each reviewed state there.
const _reviewDir = String.fromEnvironment('REVIEW_DIR');

void main() {
  setUpAll(
    _reviewDir.isEmpty
        ? ETheme.loadFontsForWidgetTests
        : ETheme.loadAssetsForWidgetTests,
  );

  late Directory workspace;
  setUp(() => workspace = Directory.systemTemp.createTempSync('commit_all_'));
  tearDown(() => workspace.deleteSync(recursive: true));

  testWidgets('commits every repo with its own message, then closes', (
    tester,
  ) async {
    final books = _repo('books', hasPushRemote: true);
    final infra = _repo('infra');
    await _openDialog(tester, [books, infra]);
    expect(_shows('2 of 2 repos'), isTrue);
    await _savePicture(tester, 'ready');
    await tester.enterText(
      find.widgetWithText(TextField, 'Change infra'),
      'My own words',
    );
    await tester.pump();

    await tester.tap(find.text('Commit all, push 1'));
    await tester.pump();
    books.succeed();
    infra.succeed();
    await tester.pumpAndSettle();

    expect(_dialogIsOpen, isFalse);
    expect(books.committedMessages, ['Change books']);
    expect(infra.committedMessages, ['My own words']);
    expect(_shows('Open'), isTrue);
  });

  testWidgets('says whose unfinished changes a commit would take', (
    tester,
  ) async {
    final booksFolder = path.join(workspace.path, 'books');
    AgentWork agent(String name, AgentState state) => AgentWork(
      sessionId: name,
      name: name,
      state: state,
      changedFiles: [path.join(booksFolder, 'a.dart')],
    );
    final List<AgentWork> agents = [
      agent('Add shelves', AgentState.working),
      agent('Fix covers', AgentState.finished),
    ];
    await _openDialog(tester, [
      _repo('books', unfinishedAgents: agents.unfinishedIn(booksFolder)),
      _repo('infra'),
    ]);
    await _savePicture(tester, 'unfinished_agent');

    expect(_shows('“Add shelves” is still working: 1 file here'), isTrue);
    expect(find.textContaining('Fix covers'), findsNothing);
  });

  testWidgets('an unticked repo is left alone', (tester) async {
    final books = _repo('books');
    final infra = _repo('infra');
    await _openDialog(tester, [books, infra]);
    await tester.tap(find.byType(Checkbox).last);
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Commit all'));
    await tester.pump();
    books.succeed();
    await tester.pumpAndSettle();

    expect(_dialogIsOpen, isFalse);
    expect(books.committedMessages, hasLength(1));
    expect(infra.committedMessages, isEmpty);
  });

  testWidgets('a failed push stays open and retries only the push', (
    tester,
  ) async {
    final books = _repo('books', hasPushRemote: true);
    final infra = _repo('infra');
    await _openDialog(tester, [books, infra]);
    await tester.tap(find.text('Commit all, push 1'));
    await tester.pump();
    books.fail('no remote', kind: RepoCommitFailureKind.committedNotPushed);
    infra.succeed();
    await tester.pumpAndSettle();
    await _savePicture(tester, 'push_failed');

    expect(_dialogIsOpen, isTrue);
    await tester.tap(find.text('Push all'));
    await tester.pump();
    books.succeed();
    await tester.pumpAndSettle();

    expect(_dialogIsOpen, isFalse);
    expect(books.committedMessages, hasLength(1));
    expect(books.pushRetryCount, 1);
    expect(infra.committedMessages, hasLength(1));
  });

  for (final screen in [
    EScreenFixture.ethansIphone,
    EScreenFixture.macWindow(width: 900, height: 900, pixelRatio: 1),
  ]) {
    testWidgets('each message can show its changes on ${screen.name}', (
      tester,
    ) async {
      await _openDialog(tester, [
        _repo('books'),
        _repo('infra'),
      ], screen: screen);
      expect(find.text('Show changes · 1 file'), findsNWidgets(2));
      expect(find.textContaining('class B {}'), findsNothing);

      await tester.tap(find.text('Show changes · 1 file').first);
      await tester.pumpAndSettle();
      expect(find.text('a.dart'), findsOneWidget);
      expect(find.textContaining('class B {}'), findsNothing);
      await tester.tap(find.text('a.dart'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('class B {}'), findsOneWidget);
      expect(find.text('Show changes · 1 file'), findsOneWidget);
      await _savePicture(tester, 'changes_${screen.platform.name}');

      await tester.tap(find.text('Hide changes · 1 file'));
      await tester.pumpAndSettle();
      expect(find.textContaining('class B {}'), findsNothing);
    }, variant: TargetPlatformVariant.only(screen.platform));
  }

  testWidgets('without the LLM a message can be written by hand', (
    tester,
  ) async {
    final books = _repo('books', statusCode: 500);
    await _openDialog(tester, [books]);
    expect(_shows('1 without a message: write one or untick'), isTrue);
    expect(find.textContaining('LLM proxy failed (500)'), findsOneWidget);
    await _savePicture(tester, 'llm_failed');
    await tester.enterText(find.byType(TextField), 'By hand');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Commit all'));
    await tester.pump();
    books.succeed();
    await tester.pumpAndSettle();

    expect(_dialogIsOpen, isFalse);
    expect(books.committedMessages, ['By hand']);
  });

  testWidgets('closing while messages are being written commits nothing', (
    tester,
  ) async {
    final reply = Completer<void>();
    final books = _repo('books', replyAfter: reply.future);
    await _openDialog(tester, [books]);
    expect(find.byIcon(Icons.hourglass_empty_rounded), findsWidgets);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    reply.complete();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(_dialogIsOpen, isFalse);
    expect(books.committedMessages, isEmpty);
  });

  test('a conflicted repo refuses to commit its conflict markers', () async {
    final Directory books = _changedRepo(workspace, 'books');
    _git(books, ['commit', '-am', 'Ours']);
    _git(books, ['checkout', '-b', 'theirs', 'HEAD~1']);
    File(path.join(books.path, 'a.dart')).writeAsStringSync('class C {}\n');
    _git(books, ['commit', '-am', 'Theirs']);
    Process.runSync('git', ['merge', '-'], workingDirectory: books.path);

    await expectLater(
      GitWorkingTree.at(books.path).commitAll(
        message: 'Merge',
        push: false,
        reviewedFingerprint: 'any',
        onNotice: (_) {},
      ),
      throwsA(
        isA<RepoCommitFailed>().having(
          (failure) => failure.message,
          'message',
          contains('merge conflicts'),
        ),
      ),
    );
    expect(_headSubject(books), 'Theirs');
  });
}

bool _shows(String text) => find.text(text).evaluate().isNotEmpty;

bool get _dialogIsOpen => find.byType(CommitAllDialog).evaluate().isNotEmpty;

Future<void> _openDialog(
  WidgetTester tester,
  List<RepoWorkingTree> repos, {
  EScreenFixture? screen,
}) async {
  (screen ?? EScreenFixture.macWindow(width: 900, height: 640, pixelRatio: 1))
      .apply(tester);
  await tester.pumpWidget(
    RepaintBoundary(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ETheme.material3Dark,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => CommitAllDialog.show(context, workingTrees: repos),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  // Not pumpAndSettle: a message still being written spins until it times out.
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

/// Replies `Change <repo>` to each repo's request.
CommitMessageWriter _writer(int statusCode, Future<void>? replyAfter) =>
    CommitMessageWriter(
      llmProxy: LlmProxy(
        resolveBaseUrl: () async => 'http://proxy.test',
        appName: 'workbench',
        appSecret: 'secret',
        httpClient: MockClient((request) async {
          await replyAfter;
          final String? repoName = RegExp(r'Repository: (\w+)')
              .firstMatch(request.body)
              ?.group(1);
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {
                    'content': jsonEncode({'message': 'Change $repoName'}),
                  },
                },
              ],
            }),
            statusCode,
          );
        }),
      ),
    );

ControlledWorkingTree _repo(
  String name, {
  bool hasPushRemote = false,
  int statusCode = 200,
  Future<void>? replyAfter,
  List<AgentWork> unfinishedAgents = const [],
}) => ControlledWorkingTree(
  name: name,
  hasPushRemote: hasPushRemote,
  messageWriter: _writer(statusCode, replyAfter),
  unfinishedAgents: unfinishedAgents,
);

Future<void> _savePicture(WidgetTester tester, String name) async {
  if (_reviewDir.isEmpty) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byType(RepaintBoundary).first,
  );
  await tester.runAsync(() async {
    final ui.Image picture = await boundary.toImage(pixelRatio: 2);
    final bytes = await picture.toByteData(format: ui.ImageByteFormat.png);
    File(path.join(_reviewDir, 'commit_all_$name.png'))
        .writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Directory _changedRepo(Directory workspace, String name) {
  final repo = Directory(path.join(workspace.path, name))..createSync();
  final source = File(path.join(repo.path, 'a.dart'));
  _git(repo, ['init']);
  _git(repo, ['config', 'user.email', 'test@example.com']);
  _git(repo, ['config', 'user.name', 'Test']);
  source.writeAsStringSync('class A {}\n');
  _git(repo, ['add', '.']);
  _git(repo, ['commit', '-m', 'Initial']);
  source.writeAsStringSync('class A {}\nclass B {}\n');
  return repo;
}

String _headSubject(Directory repo) => _git(repo, ['log', '-1', '--pretty=%s']);

String _git(Directory directory, List<String> args) {
  final ProcessResult process = Process.runSync(
    'git',
    args,
    workingDirectory: directory.path,
  );
  if (process.exitCode != 0) fail('git ${args.join(' ')}: ${process.stderr}');
  return (process.stdout as String).trim();
}
