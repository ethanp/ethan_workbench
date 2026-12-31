import 'dart:io';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/commit/checkout_working_tree.dart';
import 'package:workbench/commit/commit_screen.dart';

import 'support/working_tree_samples.dart';

void main() {
  setUpAll(ETheme.loadAssetsForWidgetTests);

  testWidgets('a finished commit closes the commit screen on its own', (
    tester,
  ) async {
    final Directory repo = await _repoWithUncommittedEdit(tester);
    await _openCommitScreen(tester, repo);
    await _submitMessage(tester, buttonLabel: 'Commit');

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await _pumpUntil(
      tester,
      () => find.byType(CommitScreen).evaluate().isEmpty,
    );

    expect(find.text('Open commit'), findsOneWidget);
    expect(await _headSubject(tester, repo), 'Add class B');
  });

  testWidgets('a rejected commit stays open with the error and the message', (
    tester,
  ) async {
    final Directory repo = await _repoWithUncommittedEdit(tester);
    final hook = File(path.join(repo.path, '.git', 'hooks', 'pre-commit'));
    hook.parent.createSync(recursive: true);
    hook.writeAsStringSync('#!/bin/sh\necho "hook says no" >&2\nexit 1\n');
    await tester.runAsync(() => Process.run('chmod', ['+x', hook.path]));
    await _openCommitScreen(tester, repo);
    await _submitMessage(tester, buttonLabel: 'Commit');

    await _pumpUntil(
      tester,
      () => find.textContaining('hook says no').evaluate().isNotEmpty,
    );
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(CommitScreen), findsOneWidget);
    expect(find.text('Add class B'), findsOneWidget);
    expect(_isEnabled(tester, 'Commit'), isTrue);
  });

  testWidgets('a failed push stays open, and a successful retry closes it', (
    tester,
  ) async {
    final Directory repo = await _repoWithUncommittedEdit(tester);
    final remote = Directory('${repo.path}_remote');
    addTearDown(() {
      if (remote.existsSync()) remote.deleteSync(recursive: true);
    });
    await _git(tester, repo, ['remote', 'add', 'origin', remote.path]);
    await _openCommitScreen(tester, repo);
    await _submitMessage(tester, buttonLabel: 'Commit & push');

    await _pumpUntil(tester, () => find.text('Push').evaluate().isNotEmpty);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(CommitScreen), findsOneWidget);
    expect(await _headSubject(tester, repo), 'Add class B');

    await _git(tester, repo, ['init', '--bare', remote.path]);
    await tester.tap(find.text('Push'));
    await _pumpUntil(
      tester,
      () => find.byType(CommitScreen).evaluate().isEmpty,
    );
    expect(find.text('Open commit'), findsOneWidget);
  });

  testWidgets('going back mid-commit leaves the screen underneath open', (
    tester,
  ) async {
    final Directory repo = await _repoWithUncommittedEdit(tester);
    await _openCommitScreen(tester, repo);
    await _submitMessage(tester, buttonLabel: 'Commit');
    tester.state<NavigatorState>(find.byType(Navigator)).pop();

    // The commit has to finish while the exit animation is still running.
    await _pumpUntil(
      tester,
      () => find.textContaining('Committed ').evaluate().isNotEmpty,
      clockStep: const Duration(milliseconds: 1),
    );
    expect(await _headSubject(tester, repo), 'Add class B');
    expect(find.byType(CommitScreen), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.byType(CommitScreen), findsNothing);
    expect(find.text('Open commit'), findsOneWidget);
  });
}

Future<void> _openCommitScreen(WidgetTester tester, Directory repo) async {
  // The test renderer draws the panel shaders in software; at the default 3x
  // pixel ratio each frame takes over a second.
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(800, 600);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ETheme.material3Dark,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (context) => CommitScreen(
                workingTree: CheckoutWorkingTree(
                  gitRoot: repo.path,
                  messageWriter: unavailableMessageWriter(),
                ),
              ),
            ),
          ),
          child: const Text('Open commit'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open commit'));
  await _pumpUntil(tester, () => find.byType(TextField).evaluate().isNotEmpty);
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _submitMessage(
  WidgetTester tester, {
  required String buttonLabel,
}) async {
  await tester.enterText(find.byType(TextField), 'Add class B');
  await tester.pump();
  await tester.tap(find.widgetWithText(FilledButton, buttonLabel));
  await tester.pump();
}

bool _isEnabled(WidgetTester tester, String buttonLabel) => tester
    .widget<FilledButton>(find.widgetWithText(FilledButton, buttonLabel))
    .enabled;

/// Lets real git processes finish between frames; fails after 10 seconds.
///
/// Each frame moves the clock by [clockStep] and stops after paint:
/// rasterizing the panel shaders in software costs more than git does, and no
/// test reads pixels.
Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() isReached, {
  Duration clockStep = const Duration(milliseconds: 20),
}) async {
  final waited = Stopwatch()..start();
  while (!isReached()) {
    if (waited.elapsed > const Duration(seconds: 10)) {
      fail('The expected commit screen state was never reached.');
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
    await tester.pump(clockStep, EnginePhase.paint);
  }
}

Future<Directory> _repoWithUncommittedEdit(WidgetTester tester) async {
  final Directory repo = Directory.systemTemp.createTempSync('commit_screen_');
  addTearDown(() => repo.deleteSync(recursive: true));
  final source = File(path.join(repo.path, 'a.dart'));
  await _git(tester, repo, ['init']);
  await _git(tester, repo, ['config', 'user.email', 'test@example.com']);
  await _git(tester, repo, ['config', 'user.name', 'Test']);
  source.writeAsStringSync('class A {}\n');
  await _git(tester, repo, ['add', '.']);
  await _git(tester, repo, ['commit', '-m', 'Initial']);
  source.writeAsStringSync('class A {}\nclass B {}\n');
  return repo;
}

Future<String> _headSubject(WidgetTester tester, Directory repo) async =>
    (await _git(tester, repo, ['log', '-1', '--pretty=%s'])).trim();

Future<String> _git(
  WidgetTester tester,
  Directory repo,
  List<String> args,
) async {
  final ProcessResult? process = await tester.runAsync(
    () => Process.run('git', args, workingDirectory: repo.path),
  );
  if (process!.exitCode != 0) fail('git ${args.join(' ')}: ${process.stderr}');
  return process.stdout as String;
}
