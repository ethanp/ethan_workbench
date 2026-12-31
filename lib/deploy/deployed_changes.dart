/// What a deploy put in beyond the version installed before it: which source
/// files changed since, by the Claude session that changed them.
class const DeployedChanges({
  /// Those with most files first.
  required final List<SessionChanges> sessions,

  /// Changed files no session is known to have changed: written by hand, by
  /// another tool, or before sessions' changes were recorded.
  required final int otherFileCount,

  /// Commits since the install that hold none of the [sessions]' files, oldest
  /// first: what the release train lands from a session's own copy.
  final List<CommittedChange> otherCommits = const [],
}) {
  factory fromJson(Map<String, dynamic> json) => DeployedChanges(
    sessions: [
      for (final session in json['sessions'] as List<dynamic>)
        SessionChanges.fromJson(session as Map<String, dynamic>),
    ],
    otherFileCount: json['otherFileCount'] as int,
    // Deploys recorded before these were kept have none.
    otherCommits: [
      for (final commit in json['otherCommits'] as List<dynamic>? ?? const [])
        CommittedChange.fromJson(commit as Map<String, dynamic>),
    ],
  );

  Map<String, Object?> toJson() => {
    'sessions': [for (final session in sessions) session.toJson()],
    'otherFileCount': otherFileCount,
    'otherCommits': [for (final commit in otherCommits) commit.toJson()],
  };

  bool get isEmpty =>
      sessions.isEmpty && otherCommits.isEmpty && otherFileCount == 0;

  /// The sentences of every change that is known by one.
  List<String> get whatChanged => [
    for (final session in sessions) ...session.whatChanged,
    for (final commit in otherCommits) commit.subject,
  ];
}

/// A commit in a deploy that no session is known to have made.
class const CommittedChange({
  required final String subject,

  /// How many of the deploy's changed files it holds.
  required final int fileCount,
}) {
  factory fromJson(Map<String, dynamic> json) => CommittedChange(
    subject: json['subject'] as String,
    fileCount: json['fileCount'] as int,
  );

  Map<String, Object?> toJson() => {'subject': subject, 'fileCount': fileCount};
}

/// One session's part in a deploy.
class const SessionChanges({
  required final String sessionId,

  /// Null when it had been closed by then.
  required final String? title,
  required final int fileCount,

  /// Another session, still at work when the deploy began, had edits in what
  /// was built that it had neither committed nor asked to ship, so it may have
  /// gone out half done. Never true of the session that asked for the deploy.
  required final bool hadUncommittedEdits,

  /// The subject of each commit made since the install that holds this
  /// session's changes, oldest first. Empty when none of them were committed.
  final List<String> commitSubjects = const [],
}) {
  factory fromJson(Map<String, dynamic> json) => SessionChanges(
    sessionId: json['sessionId'] as String,
    title: json['title'] as String?,
    fileCount: json['fileCount'] as int,
    // The stored name stays, so that older records and apps still read.
    hadUncommittedEdits: json['wasUnfinished'] as bool,
    // Deploys recorded before subjects were kept have none.
    commitSubjects: (json['commitSubjects'] as List<dynamic>? ?? const [])
        .cast<String>(),
  );

  Map<String, Object?> toJson() => {
    'sessionId': sessionId,
    'title': title,
    'fileCount': fileCount,
    'wasUnfinished': hadUncommittedEdits,
    'commitSubjects': commitSubjects,
  };

  /// A sentence for each change: its commit's subject. While nothing of it is
  /// committed, [title] stands in: its feedback item's headline, else the
  /// session's name.
  List<String> get whatChanged =>
      commitSubjects.isEmpty ? [title ?? 'A closed session'] : commitSubjects;

  /// `Show sleep stages in the chart (uncommitted edits)`.
  String get whatChangedAndDoubt =>
      '${whatChanged.join('; ')}'
      '${hadUncommittedEdits ? ' (uncommitted edits)' : ''}';
}
