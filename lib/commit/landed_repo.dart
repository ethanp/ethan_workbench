import 'uncommitted_change_counts.dart';

/// Commits put on main in one run: those after [base] up to [head].
class const CommitRun({
  required final String base,
  required final String head,
}) {
  factory fromJson(Map<String, dynamic> json) =>
      CommitRun(base: json['base'] as String, head: json['head'] as String);

  static final _objectName = RegExp(r'^[0-9a-f]{7,64}$');

  /// False for anything git could read as an option or another revision.
  bool get namesCommits =>
      _objectName.hasMatch(base) && _objectName.hasMatch(head);

  Map<String, String> toJson() => {'base': base, 'head': head};
}

class const LandedCommit({
  required final String sha,
  required final String subject,
}) {
  factory fromJson(Map<String, dynamic> json) => LandedCommit(
    sha: json['sha'] as String,
    subject: json['subject'] as String,
  );

  String get shortSha => sha.substring(0, 7);

  Map<String, String> toJson() => {'sha': sha, 'subject': subject};
}

/// What a checkout on the Mac says about a repo that commits landed in.
class const LandedRepo({
  /// Its git root on the Mac: the key [SourceRepos] knows it by.
  required final String gitRoot,

  /// Null when it is not pushed to GitHub.
  required final Uri? gitHubPage,

  /// Newest first.
  required final List<LandedCommit> commits,
  required final UncommittedChangeCounts? uncommitted,
}) {
  factory fromJson(Map<String, dynamic> json) => LandedRepo(
    gitRoot: json['gitRoot'] as String,
    gitHubPage: switch (json['gitHubPage']) {
      final String page => Uri.parse(page),
      _ => null,
    },
    commits: [
      for (final commit in json['commits'] as List<dynamic>)
        LandedCommit.fromJson(commit as Map<String, dynamic>),
    ],
    uncommitted: switch (json['uncommitted']) {
      final Map<String, dynamic> counts => UncommittedChangeCounts.fromJson(
        counts,
      ),
      _ => null,
    },
  );

  Uri? pageOf(LandedCommit commit) => gitHubPage?.replace(
    pathSegments: [...gitHubPage!.pathSegments, 'commit', commit.sha],
  );

  /// The GitHub page a remote's URL names, whether `git@github.com:o/r.git`,
  /// `ssh://` or `https://`; null for any other host. Credentials in the URL
  /// are not carried over.
  static Uri? gitHubPageOfRemote(String remoteUrl) {
    final RegExpMatch? match = RegExp(
      r'^(?:git@github\.com:|(?:https|ssh)://(?:[^/@]*@)?github\.com/)([^/]+)/(.+?)(?:\.git)?/?$',
    ).firstMatch(remoteUrl);
    if (match == null) return null;
    return Uri.https('github.com', '/${match[1]}/${match[2]}');
  }

  Map<String, Object?> toJson() => {
    'gitRoot': gitRoot,
    'gitHubPage': gitHubPage?.toString(),
    'commits': [for (final commit in commits) commit.toJson()],
    'uncommitted': uncommitted?.toJson(),
  };
}
