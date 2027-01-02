import '../feedback/feedback_status.dart';
import '../session_bays/bay_holder.dart';
import '../version_skew/known_names.dart';

/// One piece of feedback as the service serves it, with what the session
/// starter reads of it. Sessions that have it are named by what Claude Code
/// calls them.
extension type const ServedFeedback(Map<String, dynamic> json) {
  String get id => json['id'] as String;
  FeedbackStatus get status =>
      FeedbackStatus.values.namedOr(json['status'], .unknown);
  bool get isResolved => status == FeedbackStatus.resolved;
  String? get claudeSession => json['claudeSession'] as String?;
  List<String> get supersededSessions =>
      (json['supersededSessions'] as List<dynamic>? ?? const []).cast<String>();

  /// The session that asked the last review, until another takes the item on or
  /// it stops being that session's to go on with.
  String? get reviewAskerSession => json['reviewAskerSession'] as String?;
  DateTime? get sessionStartedAt => _time('sessionStartedAt');
  DateTime? get resolvedAt => _time('resolvedAt');
  Map<String, dynamic>? get progress =>
      json['progress'] as Map<String, dynamic>?;
  bool get isDesignFirst => json['designFirst'] == true;
  bool get isOwnSession => json['ownSession'] == true;
  bool get hasHadSession => json['hasHadSession'] == true;
  bool get isNewToSession => json['isNewToSession'] == true;

  /// Whether it updates a campaign's list of a repo's wins.
  bool get isCampaignUpdate => json['campaignRepo'] != null;

  /// Whether a session for it would start an update, not go on with one.
  bool get isUpdateYetToBegin => json['isUpdateYetToBegin'] == true;
  bool get isUrgent => json['urgent'] == true;

  /// The session that was stopped to free its bay for an urgent item, and is
  /// the one to go on with this.
  String? get bumpedSession => json['bumpedSession'] as String?;

  /// The bay held for it, as the service decides; null when none is. Served
  /// before bays had a start, it has none.
  BayHolder? get bayHolder => json['holdsBay'] == true && claudeSession != null
      ? BayHolder(
          claudeSession: claudeSession!,
          itemIds: [id],
          since: _time('bayHeldSince') ?? sessionStartedAt,
        )
      : null;

  /// Whether the factory has what was shipped for it.
  bool get isShipped => json['shipment'] != null;

  /// The item whose session does this one's work, when they are worked as one.
  String? get jointWithId =>
      (json['joint'] as Map<String, dynamic>?)?['withId'] as String?;
  bool get isStopRequested => json['stopRequestedAt'] != null;
  bool get isInterruptDue => json['isInterruptDue'] == true;

  Map<String, dynamic>? get _question =>
      json['question'] as Map<String, dynamic>?;

  /// Whether its session asked the user something and has yet to get the answer.
  /// It waits for that however long it takes, also once its process is gone.
  bool get isAskingUser => _question != null;

  /// Whether the user has answered that, and it is for the session starter to see
  /// that the session gets it: once it has a bay, or when no hook brought it.
  bool get isAnswerDue => _question?['isAnswerDue'] == true;

  /// The session the user picked for it, when asked which takes it.
  Map<String, dynamic>? get route => json['route'] as Map<String, dynamic>?;

  List<Map<String, dynamic>> _listOf(String key) =>
      (json[key] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();

  List<Map<String, dynamic>> get reviews => _listOf('reviews');
  List<Map<String, dynamic>> get conversation => _listOf('conversation');

  bool get hasUnreadFollowUps => conversation.any(
    (message) => message['kind'] == 'followUp' && message['isRead'] != true,
  );

  /// Whether the session that has it handed it over for a review before, and
  /// was given the answer.
  bool get isContinued => supersededSessions.contains(claudeSession);

  /// The answered review that waiting feedback goes on from, or null when it
  /// waits for another reason.
  Map<String, dynamic>? get answeredReview {
    final Map<String, dynamic>? review = reviews.lastOrNull;
    final String? answeredAt = review?['answeredAt'] as String?;
    if (!isDesignFirst || claudeSession != null || answeredAt == null) {
      return null;
    }
    // Resolved and reopened since: what it goes on from is a follow-up.
    final bool isReopened = conversation.any(
      (message) =>
          message['kind'] == 'result' &&
          (message['at'] as String).compareTo(answeredAt) > 0,
    );
    return isReopened ? null : review;
  }

  /// Workbench finds the feedback a question is about by this: what the session
  /// was started for.
  String get sessionName => 'Feedback ${id.substring(0, 8)}';

  DateTime? _time(String key) => DateTime.tryParse(json[key] as String? ?? '');
}
