import 'dart:async';

import 'package:ethan_utils/ethan_utils.dart';

import 'git_commit_notice.dart';
import 'repo_working_tree.dart';

const _log = ELogger('RepoCommitSubmissions');

/// One commit or push the phone asked for, as the Mac is carrying it out.
class RepoCommitSubmission({
  /// Made up by the phone, so sending the same request again finds this
  /// submission instead of starting another.
  required final String submissionId,
  required final String repoId,
  required final List<GitCommitNotice> notices,
  required var bool finished,

  /// Why it failed; null while running and after success.
  var RepoCommitFailed? failure,
}) {
  factory fromJson(Map<String, dynamic> json) {
    final Object? failure = json['failure'];
    return RepoCommitSubmission(
      submissionId: json['submissionId'] as String,
      repoId: json['repoId'] as String,
      notices: (json['notices'] as List<dynamic>).mapL(
        (notice) => GitCommitNotice.fromJson(notice as Map<String, dynamic>),
      ),
      finished: json['finished'] as bool,
      failure: failure is Map<String, dynamic>
          ? RepoCommitFailed.fromJson(failure)
          : null,
    );
  }

  Map<String, Object?> toJson() => {
    'submissionId': submissionId,
    'repoId': repoId,
    'notices': notices.mapL((notice) => notice.toJson()),
    'finished': finished,
    'failure': failure?.toJson(),
  };
}

/// Commits and pushes the phone asked for. They run to the end here whether
/// or not the phone stays connected, and it asks again to learn the outcome.
class RepoCommitSubmissions({
  /// Called each time the last running submission finishes.
  required final void Function() onBecameIdle,
}) {
  /// Enough to answer a phone that was away for a while; held in memory only,
  /// so a restarted service answers "unknown" rather than guessing.
  static const _maxRemembered = 100;

  /// Oldest first.
  final Map<String, RepoCommitSubmission> _submissionsById = {};

  bool get isIdle =>
      _submissionsById.values.every((submission) => submission.finished);

  RepoCommitSubmission? find(String submissionId) =>
      _submissionsById[submissionId];

  /// Starts [commitOrPush] and returns at once. A [submissionId] seen before
  /// returns the submission it named and starts nothing. Throws
  /// [RepoCommitFailed] while another submission is running on [repoId].
  RepoCommitSubmission submit({
    required String submissionId,
    required String repoId,
    required Future<void> Function(
      void Function(GitCommitNotice notice) onNotice,
    )
    commitOrPush,
  }) {
    final RepoCommitSubmission? alreadySubmitted =
        _submissionsById[submissionId];
    if (alreadySubmitted != null) return alreadySubmitted;
    if (_submissionsById.values.any(
      (submission) => submission.repoId == repoId && !submission.finished,
    )) {
      throw const RepoCommitFailed('This repo is already being committed.');
    }
    final submission = RepoCommitSubmission(
      submissionId: submissionId,
      repoId: repoId,
      notices: [],
      finished: false,
    );
    _submissionsById[submissionId] = submission;
    _forgetOldest();
    unawaited(_run(submission, commitOrPush));
    return submission;
  }

  Future<void> _run(
    RepoCommitSubmission submission,
    Future<void> Function(void Function(GitCommitNotice notice) onNotice)
    commitOrPush,
  ) async {
    try {
      await commitOrPush(submission.notices.add);
    } on RepoCommitFailed catch (error) {
      submission.failure = error;
    } catch (error, stackTrace) {
      _log.error('Commit of ${submission.repoId} failed', error, stackTrace);
      submission.failure = RepoCommitFailed(
        error.toString(),
        kind: RepoCommitFailureKind.outcomeUnknown,
      );
    }
    submission.finished = true;
    if (isIdle) onBecameIdle();
  }

  void _forgetOldest() {
    final List<String> finishedIds = [
      for (final submission in _submissionsById.values)
        if (submission.finished) submission.submissionId,
    ];
    final int excess = _submissionsById.length - _maxRemembered;
    if (excess <= 0) return;
    finishedIds.take(excess).forEach(_submissionsById.remove);
  }
}
