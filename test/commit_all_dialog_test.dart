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
import 'package:workbench/commit/checkout_working_tree.dart';
import 'package:workbench/commit/commit_all_dialog.dart';
import 'package:workbench/commit/commit_message_writer.dart';
import 'package:workbench/commit/git_working_tree.dart';
import 'package:workbench/commit/repo_working_tree.dart';

/// Set to write a picture of each reviewed state there.
const _reviewDir = String.fromEnvironment('REVIEW_DIR');

void main() {
  setUpAll(ETheme.loadAssetsForWidgetTests);

  late Directory workspace;
  setUp(() => workspace = Directory.systemTemp.createTempSync('commit_all_'));
  tearDown(() => workspace.deleteSync(recursive: true));

  testWidgets('commits every repo, pushes the one with a remote, then closes', (
    tester,
  ) async {
    final Directory books = _changedRepo(workspace, 'books');
    final Directory infra = _changedRepo(workspace, 'infra');
    final Directory remote = _bareRemote(workspace, books);
    await _openDialog(tester, [books, infra]);
    await _pumpUntil(tester, () => _shows('2 of 2 repos'));
    await _savePicture(tester, 'ready');
    await tester.enterText(
      find.widgetWithText(TextField, 'Change infra'),
      'My own words',
    );
    await tester.pump();

    await tester.tap(find.text('Commit all, push 1'));
    await _pumpUntil(tester, () => !_dialogIsOpen);

    expect(_headSubject(books), 'Change books');
    expect(_headSubject(infra), 'My own words');
    expect(
      _git(workspace, ['--git-dir=${remote.path}', 'log', '--pretty=%s', '-1']),
      'Change books',
    );
    expect(_shows('Open'), isTrue);
  });

  testWidgets('says whose unfinished changes a commit would take', (
    tester,
  ) async {
    final Directory books = _changedRepo(workspace, 'books');
    final Directory infra = _changedRepo(workspace, 'infra');
    AgentWork agent(String name, AgentState state) => AgentWork(
      sessionId: name,
      name: name,
      state: state,
      changedFiles: [path.join(books.path, 'a.dart')],
    );
    await _openDialog(
      tester,
      [books, infra],
      agents: [
        agent('Add shelves', AgentState.working),
        agent('Fix covers', AgentState.finished),
      ],
    );
    await _pumpUntil(tester, () => _shows('2 of 2 repos'));
    await _savePicture(tester, 'unfinished_agent');

    expect(_shows('“Add shelves” is still working: 1 file here'), isTrue);
    expect(find.textContaining('Fix covers'), findsNothing);
  });

  testWidgets('an unticked repo is left alone', (tester) async {
    final Directory books = _changedRepo(workspace, 'books');
    final Directory infra = _changedRepo(workspace, 'infra');
    await _openDialog(tester, [books, infra]);
    await _pumpUntil(tester, () => _shows('2 of 2 repos'));
    await tester.tap(find.byType(Checkbox).last);
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Commit all'));
    await _pumpUntil(tester, () => !_dialogIsOpen);

    expect(_headSubject(books), 'Change books');
    expect(_headSubject(infra), 'Initial');
  });

  testWidgets('a failed push stays open and retries only the push', (
    tester,
  ) async {
    final Directory books = _changedRepo(workspace, 'books');
    final Directory infra = _changedRepo(workspace, 'infra');
    final remotePath = path.join(workspace.path, 'remote.git');
    _git(books, ['remote', 'add', 'origin', remotePath]);
    await _openDialog(tester, [books, infra]);
    await _pumpUntil(tester, () => _shows('2 of 2 repos'));
    await tester.tap(find.text('Commit all, push 1'));
    await _pumpUntil(tester, () => _shows('Push all'));
    await tester.pump(const Duration(seconds: 1));
    await _savePicture(tester, 'push_failed');

    expect(_dialogIsOpen, isTrue);
    expect(_headSubject(books), 'Change books');
    expect(_headSubject(infra), 'Change infra');

    _git(workspace, ['init', '--bare', remotePath]);
    await tester.tap(find.text('Push all'));
    await _pumpUntil(tester, () => !_dialogIsOpen);
    expect(_git(books, ['rev-list', '--count', 'HEAD']), '2');
  });

  for (final screen in [
    EScreenFixture.ethansIphone,
    EScreenFixture.macWindow(width: 900, height: 900, pixelRatio: 1),
  ]) {
    testWidgets('each message can show its changes on ${screen.name}', (
      tester,
    ) async {
      final Directory books = _changedRepo(workspace, 'books');
      final Directory infra = _changedRepo(workspace, 'infra');
      await _openDialog(tester, [books, infra], screen: screen);
      await _pumpUntil(tester, () => _shows('2 of 2 repos'));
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
    final Directory books = _changedRepo(workspace, 'books');
    await _openDialog(tester, [books], statusCode: 500);
    await _pumpUntil(
      tester,
      () => _shows('1 without a message: write one or untick'),
    );
    expect(find.textContaining('LLM proxy failed (500)'), findsOneWidget);
    await _savePicture(tester, 'llm_failed');
    await tester.enterText(find.byType(TextField), 'By hand');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Commit all'));
    await _pumpUntil(tester, () => !_dialogIsOpen);
    expect(_headSubject(books), 'By hand');
  });

  testWidgets('closing while messages are being written commits nothing', (
    tester,
  ) async {
    final Directory books = _changedRepo(workspace, 'books');
    await _openDialog(tester, [books]);
    await tester.tap(find.text('Close'));
    await _pumpUntil(tester, () => !_dialogIsOpen);
    for (var attempt = 0; attempt < 25; attempt++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(tester.takeException(), isNull);
    expect(_headSubject(books), 'Initial');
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
  List<Directory> repos, {
  int statusCode = 200,
  EScreenFixture? screen,
  List<AgentWork> agents = const [],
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
            onPressed: () => CommitAllDialog.show(
              context,
              workingTrees: [
                for (final repo in repos)
                  CheckoutWorkingTree(
                    gitRoot: repo.path,
                    messageWriter: _writer(statusCode),
                    unfinishedAgents: agents.unfinishedIn(repo.path),
                  ),
              ],
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

/// Replies `Change <repo>` to each repo's request.
CommitMessageWriter _writer(int statusCode) => CommitMessageWriter(
  llmProxy: LlmProxy(
    resolveBaseUrl: () async => 'http://proxy.test',
    appName: 'workbench',
    appSecret: 'secret',
    httpClient: MockClient((request) async {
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

/// Lets real git processes finish between frames; fails after about 10 seconds.
Future<void> _pumpUntil(WidgetTester tester, bool Function() isReached) async {
  for (var attempt = 0; attempt < 500; attempt++) {
    if (isReached()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  fail('The expected Commit all state was never reached.');
}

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

Directory _bareRemote(Directory workspace, Directory repo) {
  final remote = Directory(path.join(workspace.path, 'remote.git'));
  _git(workspace, ['init', '--bare', remote.path]);
  _git(repo, ['remote', 'add', 'origin', remote.path]);
  return remote;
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
