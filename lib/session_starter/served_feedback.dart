import '../feedback/feedback_status.dart';
import '../feedback_service/campaign.dart';

/// One piece of feedback as the service serves it, with what the session
/// starter reads of it. Sessions that have it are named by what Claude Code
/// calls them.
extension type const ServedFeedback(Map<String, dynamic> json) {
  String get id => json['id'] as String;
  FeedbackStatus get status =>
      FeedbackStatus.values.byName(json['status'] as String);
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

  /// The campaign whose step it is, when it is a campaign's.
  String? get campaignId => json['campaignId'] as String?;
  CampaignStep? get campaignStep =>
      CampaignStep.of(campaignId: campaignId, stored: json['campaignStep']);
  bool get isUrgent => json['urgent'] == true;

  /// The session that was stopped to free its bay for an urgent item, and is
  /// the one to go on with this.
  String? get bumpedSession => json['bumpedSession'] as String?;
  bool get holdsBay => json['holdsBay'] == true;

  /// The item whose session does this one's work, when they are worked as one.
  String? get jointWithId =>
      (json['joint'] as Map<String, dynamic>?)?['withId'] as String?;
  bool get isStopRequested => json['stopRequestedAt'] != null;
  bool get isInterruptDue => json['isInterruptDue'] == true;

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
