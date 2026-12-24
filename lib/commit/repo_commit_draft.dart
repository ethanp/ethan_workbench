import 'package:flutter/widgets.dart';

import 'diff_file_expansion.dart';
import 'git_commit_notice.dart';
import 'repo_working_tree.dart';
import 'uncommitted_changes.dart';

enum RepoCommitPhase() {
  writingMessage,

  /// Waiting for a decision: the first one, or a retry after a failure.
  reviewing,

  /// Committing, pushing, or both.
  running,
  finished,
}

/// One repo's place in Commit all: its changes and drafted message, then its
/// commit and push. Work already started goes on after [dispose]; it only
/// stops reporting.
class RepoCommitDraft({required final RepoWorkingTree workingTree})
    extends ChangeNotifier {
  final messageController = TextEditingController();
  final fileExpansion = DiffFileExpansion.startingCollapsed();

  RepoCommitPhase _phase = RepoCommitPhase.writingMessage;
  UncommittedChanges? _changes;
  var _changesShown = false;
  var _included = true;
  var _commitCompleted = false;
  GitCommitNotice? _notice;
  var _disposed = false;

  RepoCommitPhase get phase => _phase;

  /// What a commit now would commit; null until the diff has been read.
  UncommittedChanges? get changes => _changes;

  /// The files behind the message are listed under it.
  bool get changesShown => _changesShown;

  bool get hasPushRemote => _changes?.hasPushRemote ?? false;

  /// Ticked to be part of Commit all.
  bool get included => _included;

  /// Committed, but its push has not succeeded: only the push is left.
  bool get awaitsPushOnly =>
      _commitCompleted && _phase != RepoCommitPhase.finished;

  /// The latest progress line or failure.
  GitCommitNotice? get notice => _notice;

  bool get isReadyToCommit =>
      _phase == RepoCommitPhase.reviewing &&
      (_commitCompleted ||
          (_changes != null && messageController.text.trim().isNotEmpty));

  void setIncluded(bool included) {
    _included = included;
    _notify();
  }

  void toggleChangesShown() {
    _changesShown = !_changesShown;
    _notify();
  }

  /// Reads the diff and replaces the message with a drafted one. On failure
  /// the message is left as it was, to write by hand or retry.
  Future<void> writeMessage() async {
    _phase = RepoCommitPhase.writingMessage;
    _notice = null;
    _notify();
    try {
      _changes = await workingTree.readChanges();
      if (_disposed) return;
      _notify();
      final String message = await workingTree.draftMessage();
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
  /// and back in [RepoCommitPhase.reviewing], with the changes read again if
  /// they are no longer the ones shown.
  Future<void> commitAndPushWhereRemote() async {
    _phase = RepoCommitPhase.running;
    _notify();
    try {
      if (_commitCompleted) {
        await workingTree.pushCommitted(onNotice: _showNotice);
      } else {
        await workingTree.commitAll(
          message: messageController.text,
          reviewed: _changes!,
          onNotice: _showNotice,
        );
      }
      _phase = RepoCommitPhase.finished;
    } catch (error) {
      final RepoCommitFailureKind? kind = error is RepoCommitFailed
          ? error.kind
          : null;
      if (kind == RepoCommitFailureKind.committedNotPushed) {
        _commitCompleted = true;
      }
      _notice = GitCommitNotice.danger(error.toString());
      if (kind == RepoCommitFailureKind.reviewOutdated ||
          kind == RepoCommitFailureKind.outcomeUnknown) {
        await _readChangesAgain();
      }
      _phase = RepoCommitPhase.reviewing;
    }
    _notify();
  }

  /// Until this succeeds there is nothing to have reviewed, so nothing can be
  /// committed. A repo found clean is unticked: there is nothing left to do.
  Future<void> _readChangesAgain() async {
    _changes = null;
    _notify();
    try {
      final UncommittedChanges changes = await workingTree.readChanges();
      _changes = changes;
      if (changes.counts.isClean) _included = false;
    } catch (error) {
      _notice = GitCommitNotice.danger('${_notice!.text}\n$error');
    }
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
    fileExpansion.dispose();
    super.dispose();
  }
}
