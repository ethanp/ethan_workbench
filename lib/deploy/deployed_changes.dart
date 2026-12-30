/// What a deploy put in beyond the version installed before it: which source
/// files changed since, by the Claude session that changed them.
class const DeployedChanges({
  /// Those with most files first.
  required final List<SessionChanges> sessions,

  /// Changed files no session is known to have changed: written by hand, by
  /// another tool, or before sessions' changes were recorded.
  required final int otherFileCount,
}) {
  factory fromJson(Map<String, dynamic> json) => DeployedChanges(
    sessions: [
      for (final session in json['sessions'] as List<dynamic>)
        SessionChanges.fromJson(session as Map<String, dynamic>),
    ],
    otherFileCount: json['otherFileCount'] as int,
  );

  Map<String, Object?> toJson() => {
    'sessions': [for (final session in sessions) session.toJson()],
    'otherFileCount': otherFileCount,
  };

  bool get isEmpty => sessions.isEmpty && otherFileCount == 0;
}

/// One session's part in a deploy.
class const SessionChanges({
  required final String sessionId,

  /// Null when it had been closed by then.
  required final String? title,
  required final int fileCount,

  /// Another session's work that was not done when the deploy began, so that
  /// it may have gone out half finished. Never true of the session that asked
  /// for the deploy.
  required final bool wasUnfinished,
}) {
  factory fromJson(Map<String, dynamic> json) => SessionChanges(
    sessionId: json['sessionId'] as String,
    title: json['title'] as String?,
    fileCount: json['fileCount'] as int,
    wasUnfinished: json['wasUnfinished'] as bool,
  );

  Map<String, Object?> toJson() => {
    'sessionId': sessionId,
    'title': title,
    'fileCount': fileCount,
    'wasUnfinished': wasUnfinished,
  };

  String get name => title ?? 'A closed session';

  /// `Fix sleep chart (not finished)`.
  String get nameAndDoubt => wasUnfinished ? '$name (not finished)' : name;
}
