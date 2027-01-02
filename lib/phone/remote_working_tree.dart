import 'dart:async';
import 'dart:math';

import '../agents/agent_work.dart';
import '../commit/git_commit_notice.dart';
import '../commit/repo_commit_submissions.dart';
import '../commit/repo_working_tree.dart';
import '../commit/uncommitted_changes.dart';
import '../commit/file_diff.dart';
import 'deploy_http_client.dart';
import 'server_request_exception.dart';

/// Uncommitted changes in a checkout on the Mac.
class RemoteDiff({
  required final DeployServerClient server,

  /// Which repo or app folder, in the service's own terms.
  required final Map<String, String> query,
  @override required final String name,
}) implements UncommittedDiff {
  @override
  Future<UncommittedChanges> readChanges() async => UncommittedChanges.fromJson(
    await server.getJson('/repos/changes', query: query),
  );

  @override
  Future<FileDiff> readWholeFile(String filePath) async => FileDiff.fromJson(
    await server.getJson(
      '/repos/changes/file',
      query: {...query, 'path': filePath},
    ),
  );
}

/// A repo the Mac commits and pushes for the phone.
///
/// The Mac carries a submission out by itself; the phone only follows it. So
/// when the connection drops, the phone sends the same submission again,
/// which the Mac recognizes, and success is only ever the Mac's own word.
class RemoteWorkingTree({
  required super.server,
  required final String repoId,
  required super.name,
  @override final List<AgentWork> unfinishedAgents = const [],

  /// Between two questions to the Mac.
  final Duration _askAgainAfter = const Duration(milliseconds: 500),
  final Duration _retryAfter = const Duration(seconds: 3),
}) extends RemoteDiff implements RepoWorkingTree {
  this : super(query: {'repoId': repoId});

  /// Unanswered requests in a row before giving up. Counted, not timed: a
  /// phone asleep in a pocket is not trying.
  static const _maxUnanswered = 15;
  static const _answerTimeout = Duration(seconds: 8);

  @override
  Future<String> draftMessage() async =>
      (await server.postJson('/repos/draft-message', {
            'repoId': repoId,
          }))['message']
          as String;

  @override
  Future<void> commitAll({
    required String message,
    required UncommittedChanges reviewed,
    required void Function(GitCommitNotice notice) onNotice,
  }) => _submitAndFollow(
    '/repos/commit',
    {
      'message': message,
      'fingerprint': reviewed.fingerprint,
      'push': reviewed.hasPushRemote,
    },
    onNotice: onNotice,
    neverStarted: RepoCommitFailureKind.nothingCommitted,
    outcomeUnknown: const RepoCommitFailed(
      "Lost the Mac before it said how the commit went. What's left "
      'uncommitted shows whether it did.',
      kind: RepoCommitFailureKind.outcomeUnknown,
    ),
  );

  /// Pushing twice is harmless, so whatever goes wrong, Push can be pressed
  /// again.
  @override
  Future<void> pushCommitted({
    required void Function(GitCommitNotice notice) onNotice,
  }) => _submitAndFollow(
    '/repos/push',
    const {},
    onNotice: onNotice,
    neverStarted: RepoCommitFailureKind.committedNotPushed,
    outcomeUnknown: const RepoCommitFailed(
      'Lost the Mac before it said how the push went. Push again to be sure.',
      kind: RepoCommitFailureKind.committedNotPushed,
    ),
  );

  Future<void> _submitAndFollow(
    String path,
    Map<String, Object?> fields, {
    required void Function(GitCommitNotice notice) onNotice,
    required RepoCommitFailureKind neverStarted,
    required RepoCommitFailed outcomeUnknown,
  }) async {
    final String submissionId = _newSubmissionId();
    RepoCommitSubmission? submission;
    // A request that got no answer may still have reached the Mac.
    var mayHaveReachedMac = false;
    var unansweredInARow = 0;
    var noticesShown = 0;
    while (true) {
      final RepoCommitSubmission latest;
      try {
        latest = RepoCommitSubmission.fromJson(
          submission == null
              ? await server.postJson(path, {
                  ...fields,
                  'repoId': repoId,
                  'submissionId': submissionId,
                }, timeout: _answerTimeout)
              : await server.getJson(
                  '/repos/submissions/$submissionId',
                  timeout: _answerTimeout,
                ),
        );
      } catch (error) {
        final bool refused =
            error is ServerRequestException && error.statusCode != null;
        if (submission == null && !mayHaveReachedMac) {
          if (refused ||
              error is ServerUnreachableException &&
                  !error.cause.mayHaveReachedMac) {
            throw RepoCommitFailed(error.toString(), kind: neverStarted);
          }
          mayHaveReachedMac = true;
        }
        // Refused after it may have started: the Mac restarted, and no longer
        // knows this submission.
        if (refused || ++unansweredInARow >= _maxUnanswered) {
          throw outcomeUnknown;
        }
        onNotice(
          GitCommitNotice.info(
            '${error is ServerUnreachableException ? error.cause.headline : error} '
            "Still trying; it won't commit twice.",
          ),
        );
        await Future<void>.delayed(_retryAfter);
        continue;
      }
      submission = latest;
      unansweredInARow = 0;
      latest.notices.skip(noticesShown).forEach(onNotice);
      noticesShown = latest.notices.length;
      if (latest.finished) {
        final RepoCommitFailed? failure = latest.failure;
        if (failure == null) return;
        // A Mac that restarted takes a repeated submission for a new one, and
        // then finds its own earlier commit in the way.
        if (mayHaveReachedMac &&
            failure.kind == RepoCommitFailureKind.reviewOutdated) {
          throw outcomeUnknown;
        }
        throw failure;
      }
      await Future<void>.delayed(_askAgainAfter);
    }
  }

  static String _newSubmissionId() {
    final random = Random.secure();
    return [
      for (var index = 0; index < 16; index++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
  }
}
