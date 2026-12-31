import 'dart:async';

import 'package:workbench/agents/agent_work.dart';
import 'package:workbench/commit/git_commit_notice.dart';
import 'package:workbench/code/dart_contract_types.dart';
import 'package:workbench/commit/commit_message_writer.dart';
import 'package:ethan_sync/ethan_sync.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:workbench/commit/repo_working_tree.dart';
import 'package:workbench/commit/uncommitted_changes.dart';
import 'package:workbench/commit/uncommitted_change_counts.dart';
import 'package:workbench/commit/file_diff.dart';

/// Changes already read whole: [wholeFiles] answers for the ones that are
/// excerpts.
class const SampleDiff({
  final List<FileDiff> files = const [],
  final List<FileDiff> wholeFiles = const [],
}) implements UncommittedDiff {
  @override
  String get name => 'sample';

  @override
  Future<UncommittedChanges> readChanges() async => UncommittedChanges(
    files: files,
    counts: UncommittedChangeCounts.clean,
    hasPushRemote: false,
    contractTypes: const DartContractTypes(),
    fingerprint: null,
  );

  @override
  Future<FileDiff> readWholeFile(String filePath) async =>
      wholeFiles.firstWhere(
        (file) => file.path == filePath,
        orElse: () => throw RepoCommitFailed('$filePath has no changes now.'),
      );
}

/// Drafts nothing: its LLM always answers 500.
CommitMessageWriter unavailableMessageWriter() => CommitMessageWriter(
  llmProxy: LlmProxy(
    resolveBaseUrl: () async => 'http://proxy.test',
    appName: 'workbench',
    appSecret: 'secret',
    httpClient: MockClient((request) async => http.Response('', 500)),
  ),
);

/// A repo whose commit and push end only when the test says so, so what a
/// screen does meanwhile does not depend on how fast the Mac is. Real git is
/// for plain tests: a widget test's clock does not wait for a process.
class ControlledWorkingTree({
  @override final String name = 'sample',
  final bool hasPushRemote = false,
  CommitMessageWriter? messageWriter,
  @override final List<AgentWork> unfinishedAgents = const [],
}) implements RepoWorkingTree {
  final CommitMessageWriter _messageWriter =
      messageWriter ?? unavailableMessageWriter();
  final List<String> committedMessages = [];
  var pushRetryCount = 0;
  var _underWay = Completer<void>();

  /// Ends the commit or push under way.
  void succeed() => _underWay.complete();

  void fail(
    String message, {
    RepoCommitFailureKind kind = RepoCommitFailureKind.nothingCommitted,
  }) => _underWay.completeError(RepoCommitFailed(message, kind: kind));

  @override
  Future<UncommittedChanges> readChanges() async => UncommittedChanges(
    files: [
      FileDiff.untracked(
        relativePath: 'a.dart',
        contentLines: const ['class B {}'],
        isBinary: false,
      ),
    ],
    counts: const UncommittedChangeCounts(added: 1, removed: 0, isClean: false),
    hasPushRemote: hasPushRemote,
    contractTypes: const DartContractTypes(),
    fingerprint: 'reviewed',
  );

  @override
  Future<FileDiff> readWholeFile(String filePath) async =>
      (await readChanges()).files.single;

  @override
  Future<String> draftMessage() async => _messageWriter.write(
    repoName: name,
    files: (await readChanges()).files,
    recentSubjects: const [],
  );

  @override
  Future<void> commitAll({
    required String message,
    required UncommittedChanges reviewed,
    required void Function(GitCommitNotice notice) onNotice,
  }) {
    committedMessages.add(message);
    return (_underWay = Completer<void>()).future;
  }

  @override
  Future<void> pushCommitted({
    required void Function(GitCommitNotice notice) onNotice,
  }) {
    pushRetryCount++;
    return (_underWay = Completer<void>()).future;
  }
}
