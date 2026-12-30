import 'package:path/path.dart' as path;

import '../agents/agent_work.dart';
import 'commit_message_writer.dart';
import 'git_commit_notice.dart';
import 'git_working_tree.dart';
import 'repo_working_tree.dart';
import 'uncommitted_change_counts.dart';
import 'uncommitted_changes.dart';
import 'uncommitted_file_diff.dart';

/// Uncommitted changes under one folder of a checkout on this Mac.
class CheckoutFolderDiff({
  required final String gitRoot,
  required final String folderPath,
  @override required final String name,
}) implements UncommittedDiff {
  late final GitWorkingTree _gitWorkingTree = GitWorkingTree.at(gitRoot);
  late final String _withinFolder = path.relative(folderPath, from: gitRoot);

  @override
  Future<UncommittedChanges> readChanges() async => UncommittedChanges(
    files: await _gitWorkingTree.fileDiffs(withinFolder: _withinFolder),
    counts: await _gitWorkingTree.changeCounts(withinFolder: _withinFolder),
    hasPushRemote: await _gitWorkingTree.hasPushRemote,
    fingerprint: null,
    contractTypes: await _gitWorkingTree.dartContractTypes,
  );

  @override
  Future<UncommittedFileDiff> readWholeFile(String filePath) async =>
      (await _gitWorkingTree.fileDiffs(withinFolder: _withinFolder))
          .changedFileAt(filePath);
}

/// One session's changes in one repo, on this Mac.
class CheckoutSessionDiff({required final SessionRepoDiff repoDiff})
    implements UncommittedDiff {
  late final GitWorkingTree _gitWorkingTree = GitWorkingTree.at(
    repoDiff.checkout,
  );

  @override
  String get name => repoDiff.repoName;

  @override
  Future<UncommittedChanges> readChanges() async {
    final List<UncommittedFileDiff> files = await _sessionFiles();
    return UncommittedChanges(
      files: files,
      counts: UncommittedChangeCounts(
        added: files.fold(0, (sum, file) => sum + file.added),
        removed: files.fold(0, (sum, file) => sum + file.removed),
        isClean: files.isEmpty,
      ),
      hasPushRemote: false,
      fingerprint: null,
      contractTypes: await _gitWorkingTree.dartContractTypes,
    );
  }

  @override
  Future<UncommittedFileDiff> readWholeFile(String filePath) async =>
      (await _sessionFiles()).changedFileAt(filePath);

  /// Only the files listed as the session's: a checkout under Active/ holds
  /// other sessions' changes too.
  Future<List<UncommittedFileDiff>> _sessionFiles() async {
    final Set<String> listed = {for (final file in repoDiff.files) file.path};
    return [
      for (final file in await _gitWorkingTree.fileDiffs(base: repoDiff.base))
        // A copy is the session's alone, so what it changed since is too.
        if (repoDiff.isInCopy || listed.contains(file.path)) file,
    ];
  }
}

/// A checkout on this Mac.
class CheckoutWorkingTree({
  required final String gitRoot,
  required final CommitMessageWriter _messageWriter,
  @override final List<AgentWork> unfinishedAgents = const [],
}) implements RepoWorkingTree {
  late final GitWorkingTree _gitWorkingTree = GitWorkingTree.at(gitRoot);

  @override
  String get name => path.basename(gitRoot);

  @override
  Future<UncommittedChanges> readChanges() async {
    // Before the diff: an edit landing in between then makes the commit
    // refuse, instead of committing something the diff never showed.
    final String fingerprint = await _gitWorkingTree.commitFingerprint;
    return UncommittedChanges(
      files: await _gitWorkingTree.fileDiffs(),
      counts: await _gitWorkingTree.changeCounts(),
      hasPushRemote: await _gitWorkingTree.hasPushRemote,
      fingerprint: fingerprint,
      contractTypes: await _gitWorkingTree.dartContractTypes,
    );
  }

  @override
  Future<UncommittedFileDiff> readWholeFile(String filePath) async =>
      (await _gitWorkingTree.fileDiffs()).changedFileAt(filePath);

  @override
  Future<String> draftMessage() async => _messageWriter.write(
    repoName: name,
    files: await _gitWorkingTree.fileDiffs(),
    recentSubjects: await _gitWorkingTree.recentCommitSubjects(),
  );

  @override
  Future<void> commitAll({
    required String message,
    required UncommittedChanges reviewed,
    required void Function(GitCommitNotice notice) onNotice,
  }) => _gitWorkingTree.commitAll(
    message: message,
    push: reviewed.hasPushRemote,
    reviewedFingerprint: reviewed.fingerprint!,
    onNotice: onNotice,
  );

  @override
  Future<void> pushCommitted({
    required void Function(GitCommitNotice notice) onNotice,
  }) => _gitWorkingTree.pushCommitted(onNotice: onNotice);
}

extension on List<UncommittedFileDiff> {
  /// Looks [filePath] up among the changed files, so a path that names
  /// anything else on this Mac reads nothing.
  UncommittedFileDiff changedFileAt(String filePath) => firstWhere(
    (file) => file.path == filePath,
    orElse: () => throw RepoCommitFailed('$filePath has no changes now.'),
  );
}
