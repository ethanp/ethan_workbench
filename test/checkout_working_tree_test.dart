import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/commit/checkout_working_tree.dart';
import 'package:workbench/commit/repo_working_tree.dart';

import 'support/working_tree_samples.dart';

void main() {
  late Directory workspace;
  late Directory checkout;
  late CheckoutWorkingTree workingTree;

  setUp(() {
    workspace = Directory.systemTemp.createTempSync('checkout_tree_');
    checkout = Directory(path.join(workspace.path, 'books'))..createSync();
    final source = File(path.join(checkout.path, 'a.dart'));
    _git(checkout, ['init']);
    _git(checkout, ['config', 'user.email', 'test@example.com']);
    _git(checkout, ['config', 'user.name', 'Test']);
    source.writeAsStringSync('class A {}\n');
    _git(checkout, ['add', '.']);
    _git(checkout, ['commit', '-m', 'Initial']);
    source.writeAsStringSync('class A {}\nclass B {}\n');
    workingTree = CheckoutWorkingTree(
      gitRoot: checkout.path,
      messageWriter: unavailableMessageWriter(),
    );
  });
  tearDown(() => workspace.deleteSync(recursive: true));

  Future<void> commit() async => workingTree.commitAll(
    message: 'Add class B',
    reviewed: await workingTree.readChanges(),
    onNotice: (_) {},
  );

  Matcher failsWith(RepoCommitFailureKind kind, {String message = ''}) =>
      throwsA(
        isA<RepoCommitFailed>()
            .having((failure) => failure.kind, 'kind', kind)
            .having((failure) => failure.message, 'message', contains(message)),
      );

  test('a commit a hook rejects commits nothing and says why', () async {
    final hook = File(path.join(checkout.path, '.git', 'hooks', 'pre-commit'));
    hook.parent.createSync(recursive: true);
    hook.writeAsStringSync('#!/bin/sh\necho "hook says no" >&2\nexit 1\n');
    Process.runSync('chmod', ['+x', hook.path]);

    await expectLater(
      commit(),
      failsWith(
        RepoCommitFailureKind.nothingCommitted,
        message: 'hook says no',
      ),
    );
    expect(_git(checkout, ['log', '-1', '--pretty=%s']), 'Initial');
  });

  test(
    'a failed push keeps the commit, and only the push is retried',
    () async {
      final remotePath = path.join(workspace.path, 'remote.git');
      _git(checkout, ['remote', 'add', 'origin', remotePath]);

      await expectLater(
        commit(),
        failsWith(RepoCommitFailureKind.committedNotPushed),
      );
      expect(_git(checkout, ['log', '-1', '--pretty=%s']), 'Add class B');

      _git(workspace, ['init', '--bare', remotePath]);
      await workingTree.pushCommitted(onNotice: (_) {});
      expect(
        _git(workspace, ['--git-dir=$remotePath', 'log', '-1', '--pretty=%s']),
        'Add class B',
      );
    },
  );
}

String _git(Directory directory, List<String> args) {
  final ProcessResult process = Process.runSync(
    'git',
    args,
    workingDirectory: directory.path,
  );
  if (process.exitCode != 0) fail('git ${args.join(' ')}: ${process.stderr}');
  return (process.stdout as String).trim();
}
