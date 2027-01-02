import '../agents/agent_work.dart';
import 'git_commit_notice.dart';
import 'uncommitted_changes.dart';
import 'file_diff.dart';
import '../version_skew/known_names.dart';

/// Uncommitted changes to read: a whole repo's, or one app's folder of it.
/// The checkout is on this Mac or, for the phone, behind the Mac's service.
abstract interface class UncommittedDiff() {
  /// The repo's or the app's name.
  String get name;

  Future<UncommittedChanges> readChanges();

  /// A file that came back from [readChanges] as an excerpt, now with its
  /// image or its omitted lines. A very long file can still come back with
  /// [FileDiff.omittedLineCount] above 0.
  Future<FileDiff> readWholeFile(String filePath);
}

/// A repo to commit and push. Failures are [RepoCommitFailed], whose
/// [RepoCommitFailed.kind] says what became of the commit.
abstract interface class RepoWorkingTree() implements UncommittedDiff {
  /// Sessions that were still changing the repo when the list last looked. A
  /// commit takes their changes too.
  List<AgentWork> get unfinishedAgents;

  /// A commit message written from the diff.
  Future<String> draftMessage();

  /// Commits everything in the working tree, then pushes when there is a
  /// remote. Refuses, committing nothing, when the repo no longer matches
  /// [reviewed].
  Future<void> commitAll({
    required String message,
    required UncommittedChanges reviewed,
    required void Function(GitCommitNotice notice) onNotice,
  });

  /// Pushes commits already made, after [commitAll] failed at its push.
  Future<void> pushCommitted({
    required void Function(GitCommitNotice notice) onNotice,
  });
}

enum RepoCommitFailureKind() {
  nothingCommitted,

  /// Nothing committed: the repo has changed since it was reviewed.
  reviewOutdated,

  /// Only the push is left.
  committedNotPushed,

  /// The Mac stopped answering, or restarted, before it said how the commit
  /// went.
  outcomeUnknown,
}

class const RepoCommitFailed(
  final String message, {
  final RepoCommitFailureKind kind = RepoCommitFailureKind.nothingCommitted,
}) implements Exception {
  factory fromJson(Map<String, dynamic> json) => RepoCommitFailed(
    json['message'] as String,
    kind: RepoCommitFailureKind.values.namedOr(json['kind'], .outcomeUnknown),
  );

  Map<String, Object?> toJson() => {'message': message, 'kind': kind.name};

  @override
  String toString() => message;
}
