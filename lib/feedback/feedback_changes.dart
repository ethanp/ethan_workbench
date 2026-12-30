import '../commit/file_diff.dart';
import '../commit/landed_repo.dart';

/// The size of a [FeedbackChanges], served with the feedback itself.
class const FeedbackChangeCounts({
  required final int commitCount,
  required final int repoCount,
  required final int added,
  required final int removed,
}) {
  factory fromJson(Map<String, dynamic> json) => FeedbackChangeCounts(
    commitCount: json['commitCount'] as int,
    repoCount: json['repoCount'] as int,
    added: json['added'] as int,
    removed: json['removed'] as int,
  );

  String get commitsAndRepos {
    final String commits = commitCount == 1
        ? '1 commit'
        : '$commitCount commits combined';
    return '$commits, ${repoCount == 1 ? '1 repo' : '$repoCount repos'}';
  }
}

/// The combined diff of the code a piece of feedback put on main.
class const FeedbackChanges(final List<RepoFeedbackChanges> repos) {
  factory fromJson(Map<String, dynamic> json) => FeedbackChanges([
    for (final repo in json['repos'] as List<dynamic>)
      RepoFeedbackChanges.fromJson(
        repo as Map<String, dynamic>,
        runs: [
          for (final run in json['commits'] as List<dynamic>)
            if ((run as Map<String, dynamic>)['repo'] == repo['repo'])
              CommitRun.fromJson(run),
        ],
      ),
  ]);

  int get fileCount =>
      repos.fold(0, (count, repo) => count + repo.files.length);
}

class const RepoFeedbackChanges({
  /// Where it is under `Active/`, such as `Flutter/workouts`.
  required final String path,
  required final List<FileDiff> files,
  required final List<CommitRun> runs,
}) {
  /// The diff names a file once for each run of commits that could not be
  /// combined with the one before; those read as one file, in that order.
  factory fromJson(Map<String, dynamic> json, {required List<CommitRun> runs}) {
    final filesByPath = <String, FileDiff>{};
    for (final file in GitPatch.fromGitDiff(json['diff'] as String)) {
      filesByPath.update(
        file.path,
        (earlierRun) => earlierRun.followedBy(file),
        ifAbsent: () => file,
      );
    }
    return RepoFeedbackChanges(
      path: json['repo'] as String,
      files: filesByPath.values.toList(),
      runs: runs,
    );
  }

  String get name => path.split('/').last;
}
