import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/commit/commit_screen.dart';
import 'package:workbench/commit/repo_working_tree.dart';

import 'support/working_tree_samples.dart';

void main() {
  setUpAll(ETheme.loadAssetsForWidgetTests);

  testWidgets('a finished commit closes the commit screen on its own', (
    tester,
  ) async {
    final repo = ControlledWorkingTree();
    await _openCommitScreen(tester, repo);
    await _submitMessage(tester, buttonLabel: 'Commit');

    expect(find.byIcon(Icons.hourglass_empty_rounded), findsOneWidget);
    repo.succeed();
    await tester.pumpAndSettle();

    expect(find.byType(CommitScreen), findsNothing);
    expect(find.text('Open commit'), findsOneWidget);
    expect(repo.committedMessages, ['Add class B']);
  });

  testWidgets('a rejected commit stays open with the error and the message', (
    tester,
  ) async {
    final repo = ControlledWorkingTree();
    await _openCommitScreen(tester, repo);
    await _submitMessage(tester, buttonLabel: 'Commit');

    repo.fail('hook says no');
    await tester.pumpAndSettle();

    expect(find.textContaining('hook says no'), findsOneWidget);
    expect(find.byType(CommitScreen), findsOneWidget);
    expect(find.text('Add class B'), findsOneWidget);
    expect(_isEnabled(tester, 'Commit'), isTrue);
  });

  testWidgets('a failed push stays open, and a successful retry closes it', (
    tester,
  ) async {
    final repo = ControlledWorkingTree(hasPushRemote: true);
    await _openCommitScreen(tester, repo);
    await _submitMessage(tester, buttonLabel: 'Commit & push');

    repo.fail('no remote', kind: RepoCommitFailureKind.committedNotPushed);
    await tester.pumpAndSettle();
    expect(find.byType(CommitScreen), findsOneWidget);

    await tester.tap(find.text('Push'));
    await tester.pump();
    repo.succeed();
    await tester.pumpAndSettle();

    expect(find.text('Open commit'), findsOneWidget);
    expect(find.byType(CommitScreen), findsNothing);
    expect(repo.committedMessages, hasLength(1));
    expect(repo.pushRetryCount, 1);
  });

  testWidgets('going back mid-commit leaves the screen underneath open', (
    tester,
  ) async {
    final repo = ControlledWorkingTree();
    await _openCommitScreen(tester, repo);
    await _submitMessage(tester, buttonLabel: 'Commit');
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump(const Duration(milliseconds: 1));

    // The commit finishes while the exit animation is still running.
    repo.succeed();
    await tester.pump(const Duration(milliseconds: 1));
    expect(find.byType(CommitScreen), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.byType(CommitScreen), findsNothing);
    expect(find.text('Open commit'), findsOneWidget);
  });
}

Future<void> _openCommitScreen(
  WidgetTester tester,
  RepoWorkingTree repo,
) async {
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
              builder: (context) => CommitScreen(workingTree: repo),
            ),
          ),
          child: const Text('Open commit'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open commit'));
  await tester.pumpAndSettle();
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
