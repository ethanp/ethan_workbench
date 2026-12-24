import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as path;

import 'commit_message_writer.dart';
import 'git_commit_notice.dart';
import 'git_working_tree.dart';
import 'uncommitted_change_counts.dart';
import 'uncommitted_file_diff.dart';

enum RepoCommitPhase() {
  writingMessage,

  /// Waiting for a decision: the first one, or a retry after a failure.
  reviewing,

  /// Committing, pushing, or both.
  running,
  finished,
}

/// One repo's place in Commit all: its drafted message, then its commit and
/// push. Work already started goes on after [dispose]; it only stops
/// reporting.
class RepoCommitDraft({
  required final String gitRoot,
  required final CommitMessageWriter _messageWriter,
}) extends ChangeNotifier {
  final messageController = TextEditingController();
  late final GitWorkingTree _workingTree = GitWorkingTree.at(gitRoot);

  RepoCommitPhase _phase = RepoCommitPhase.writingMessage;
  UncommittedChangeCounts? _counts;
  var _hasPushRemote = false;
  var _included = true;
  var _commitCompleted = false;
  GitCommitNotice? _notice;
  var _disposed = false;

  String get repoName => path.basename(gitRoot);
  RepoCommitPhase get phase => _phase;

  /// Null until the diff has been read.
  UncommittedChangeCounts? get counts => _counts;
  bool get hasPushRemote => _hasPushRemote;

  /// Ticked to be part of Commit all.
  bool get included => _included;

  /// Committed, but its push has not succeeded: only the push is left.
  bool get awaitsPushOnly =>
      _commitCompleted && _phase != RepoCommitPhase.finished;

  /// The latest progress line or failure.
  GitCommitNotice? get notice => _notice;

  bool get isReadyToCommit =>
      _phase == RepoCommitPhase.reviewing &&
      (_commitCompleted || messageController.text.trim().isNotEmpty);

  void setIncluded(bool included) {
    _included = included;
    _notify();
  }

  /// Reads the diff and replaces the message with a drafted one. On failure
  /// the message is left as it was, to write by hand or retry.
  Future<void> writeMessage() async {
    _phase = RepoCommitPhase.writingMessage;
    _notice = null;
    _notify();
    try {
      _hasPushRemote = await _workingTree.hasPushRemote;
      _counts = await _workingTree.changeCounts();
      _notify();
      final List<UncommittedFileDiff> files = await _workingTree.fileDiffs();
      final String message = await _messageWriter.write(
        repoName: repoName,
        files: files,
        recentSubjects: await _workingTree.recentCommitSubjects(),
      );
      if (_disposed) return;
      messageController.text = message;
    } catch (error) {
      _notice = GitCommitNotice.danger(error.toString());
    }
    _phase = RepoCommitPhase.reviewing;
    _notify();
  }

  /// Commits everything in the working tree and pushes when there is a
  /// remote. After a failed push, only pushes. A failure ends in [notice]
  /// and back in [RepoCommitPhase.reviewing].
  Future<void> commitAndPushWhereRemote() async {
    _phase = RepoCommitPhase.running;
    _notify();
    try {
      if (_commitCompleted) {
        await _workingTree.pushToRemote(
          onNotice: _showNotice,
          afterCommit: true,
        );
      } else {
        await _workingTree.commitAll(
          message: messageController.text,
          push: _hasPushRemote,
          onNotice: _showNotice,
        );
      }
      _phase = RepoCommitPhase.finished;
    } catch (error) {
      if (error is GitWorkingTreeFailed && error.commitCompleted) {
        _commitCompleted = true;
      }
      _notice = GitCommitNotice.danger(error.toString());
      _phase = RepoCommitPhase.reviewing;
    }
    _notify();
  }

  void _showNotice(GitCommitNotice notice) {
    _notice = notice;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    messageController.dispose();
    super.dispose();
  }
}
