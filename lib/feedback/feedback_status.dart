/// Where a piece of feedback stands. The service decides it; nothing here or in
/// an app works it out from the other fields.
enum FeedbackStatus({
  /// Whether nothing more happens until the user does something.
  final bool needsUser = false,

  /// Whether a session is busy with it now.
  final bool isAtWork = false,
}) {
  /// The next session starts on it.
  waiting(),

  /// Ready for a session, but another item holds the queue: see
  /// [ReceivedFeedback.block].
  blocked(),
  working(isAtWork: true),

  /// Its session has the change made, and is committing, shipping and
  /// confirming the deploys. The service calls this working, and flags it.
  shipping(isAtWork: true),

  /// Its session ended without finishing it, and does not go on by itself.
  stopped(needsUser: true),

  /// The user has a design to pick or a question on a build to answer.
  review(needsUser: true),
  resolved(),

  /// What another version wrote and this one does not know.
  unknown();

  /// What the chip says while only the user can move it; else null.
  String? get needsUserLabel => switch (this) {
    review => 'Your review',
    stopped => 'Stopped',
    waiting || blocked || working || shipping || resolved || unknown => null,
  };
}
