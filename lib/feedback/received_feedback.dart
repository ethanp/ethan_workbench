import '../session_bays/answer_wait.dart';
import '../session_bays/bay_holder.dart';
import '../finishing/shipped_change.dart';
import 'design_first_step.dart';
import 'feedback_changes.dart';
import 'feedback_message.dart';
import 'feedback_review.dart';
import 'feedback_status.dart';
import 'claude_app_session.dart';
import 'picture_mark.dart';
import 'session_progress.dart';
import 'update_turn.dart';
import '../version_skew/known_names.dart';

/// What was shipped and the factory keeps failing to finish, for a reason of
/// its own rather than of the change's.
class const StuckShipment({
  /// When it first failed.
  required final DateTime since,
  required final String reason,
}) {
  factory fromJson(Map<String, dynamic> json) => StuckShipment(
    since: DateTime.parse(json['since'] as String),
    reason: json['reason'] as String,
  );
}

/// An item someone recorded that another waits for.
class const RecordedBlocker({
  required final String feedbackId,

  /// Why it has to wait for that one.
  required final String reason,

  /// Whether that item is still to be resolved.
  required final bool isOpen,
}) {
  factory fromJson(Map<String, dynamic> json) => RecordedBlocker(
    feedbackId: json['id'] as String,
    reason: json['reason'] as String,
    isOpen: json['isOpen'] as bool,
  );
}

/// Why no session has started on feedback that is ready for one: it waits for
/// other items to be resolved, or one holds the queue.
class const FeedbackBlock({
  /// The item holding the queue, or the first recorded one still open.
  required final String blockerId,

  /// Whether that item waits for the user's review, so nothing moves until
  /// they answer.
  required final bool isAwaitingReview,

  /// How many other blocked items get a session first.
  required final int aheadCount,

  /// What someone recorded that it waits for, resolved ones included; empty
  /// when only the queue holds it up.
  final List<RecordedBlocker> recorded = const [],
}) {
  factory fromJson(Map<String, dynamic> json) => FeedbackBlock(
    blockerId: json['id'] as String,
    isAwaitingReview: json['isAwaitingReview'] as bool,
    aheadCount: json['aheadCount'] as int,
    recorded: [
      for (final blocker in json['blockers'] as List<dynamic>? ?? const [])
        RecordedBlocker.fromJson(blocker as Map<String, dynamic>),
    ],
  );

  List<String> get openRecordedIds => [
    for (final blocker in recorded)
      if (blocker.isOpen) blocker.feedbackId,
  ];
}

/// That an item is worked on as one with [withId], whose session does its work.
class const JointWorkLink({
  required final String withId,
  required final DateTime at,
  final String? reason,
}) {
  factory fromJson(Map<String, dynamic> json) => JointWorkLink(
    withId: json['withId'] as String,
    at: DateTime.parse(json['at'] as String),
    reason: json['reason'] as String?,
  );
}

/// The session that was already at work when it was given this feedback.
class const SharedFeedbackSession({
  /// Another item that session is on, or was.
  required final String feedbackId,

  /// Whether the session has yet to read this feedback.
  required final bool isUnread,

  /// Why this feedback went to that session, as whoever sent it there put it.
  final String? reason,
}) {
  factory fromJson(Map<String, dynamic> json) => SharedFeedbackSession(
    feedbackId: json['id'] as String,
    isUnread: json['isUnread'] as bool,
    reason: json['reason'] as String?,
  );
}

/// What a release train that landed a shipped change left to install.
class const LandedShipment({
  /// The deploys the train queued.
  final List<String> jobIds = const [],

  /// Deploys the factory has yet to queue, being held.
  final List<UnqueuedDeploy> notQueued = const [],

  /// Deploys held back for an open workout, such as `workouts ios`.
  final List<String> afterAnyWorkout = const [],
}) {
  factory fromJson(Map<String, dynamic> json) => LandedShipment(
    jobIds: (json['jobIds'] as List<dynamic>? ?? const []).cast<String>(),
    notQueued: [
      for (final deploy in json['notQueued'] as List<dynamic>? ?? const [])
        UnqueuedDeploy.fromJson(deploy as Map<String, dynamic>),
    ],
    afterAnyWorkout: (json['afterAnyWorkout'] as List<dynamic>? ?? const [])
        .cast<String>(),
  );
}

/// That the factory could not finish a shipped change, and it waits to be taken
/// up again.
class const FactorySendBack({
  /// What failed in a few words, such as `Workbench tests failed`.
  required final String cause,

  /// All the factory said about it.
  required final String reason,
}) {
  factory fromJson(Map<String, dynamic> json) => FactorySendBack(
    cause: json['cause'] as String,
    reason: json['reason'] as String,
  );
}

/// What one session on an item has used, its subagents' tokens included.
class const SessionTokens({
  required final DateTime startedAt,
  required final int total,
}) {
  factory fromJson(Map<String, dynamic> json) => SessionTokens(
    startedAt: DateTime.parse(json['startedAt'] as String),
    total: json['total'] as int,
  );
}

/// Feedback as the service on the nucbox keeps it.
class const ReceivedFeedback({
  required final String id,

  /// The sending app's folder under `Flutter/`, such as `workouts`. Both Viant
  /// apps are `viant`.
  required final String app,

  /// Empty when only a screenshot was sent.
  required final String message,

  /// What [message] said before each edit, oldest first.
  final List<EarlierMessage> earlierMessages = const [],

  /// Whether [message] can still change: no session has begun on it.
  final bool canEdit = false,
  required final DateTime sentAt,

  /// Where it was seen, such as `iOS 430x932`.
  required final String platform,

  /// The repo whose list of wins it updates, when a campaign filed it for that.
  final String? campaignRepo,
  required final FeedbackStatus status,
  required final bool hasScreenshot,

  /// Whether a copy with the user's marks drawn on it was sent too.
  final bool hasMarkedScreenshot = false,

  /// Pictures the user attached to the [message].
  final List<FeedbackMessagePicture> pictures = const [],

  /// The user's marks on the screenshot, in their numbered order.
  final List<PictureMark> marks = const [],

  /// When work on it began, since it was sent or last reopened.
  final DateTime? startedAt,
  final DateTime? resolvedAt,

  /// Null unless a session is on it, or stopped, and has reported.
  final FeedbackProgress? progress,

  /// The Claude session that had it last, kept once it is resolved.
  final String? workedInSession,

  /// The session that last said what the Claude apps know it by.
  final ClaudeAppSession? claudeAppSession,

  /// How many sessions the work record holds, [progress]'s not among them.
  final int pastSessionCount = 0,

  /// Of every session it ever had that counted them, also once resolved.
  final List<SessionTokens> sessionTokens = const [],

  /// What it is about in one sentence, as the last session on it put it. Null
  /// until a session has said.
  final String? summary,

  /// What it is about in two or three words, for where a sentence has no room.
  /// Null until a session has said.
  final String? shortName,

  /// What was done about it.
  final String? resolution,

  /// [resolution] as one short sentence, for lists. Null on feedback resolved
  /// without one.
  final String? changeSummary,

  /// Pictures of the fix, taken by the session that made it: what was wrong,
  /// and the same view afterwards.
  final bool hasBeforeScreenshot = false,
  final bool hasAfterScreenshot = false,

  /// How big the diff of its code is. Null when none was kept.
  final FeedbackChangeCounts? changeCounts,

  /// Null for feedback that is fixed without asking the user first.
  final DesignFirstStep? designFirstStep,

  /// Every design and build review it has had, oldest first.
  final List<FeedbackReview> reviews = const [],

  /// Since when its session waits for the user's answer, also once that
  /// session's process is gone; null when it asks nothing.
  final DateTime? questionAskedAt,

  /// The finished screens a design-first build shipped with, to compare with
  /// the design. Empty until it ships, and when its session sent none.
  final List<ReviewPicture> shippedScreens = const [],

  /// Whether a session is on it that the service can have stopped.
  final bool canStop = false,

  /// The user wants it ahead of all else.
  final bool isUrgent = false,

  /// The urgent item its session was stopped for, until that session goes on.
  final String? stoppedForFeedbackId,

  /// Set while the Mac has yet to stop its session, as the user asked.
  final DateTime? stopRequestedAt,

  /// Whether what the session on it runs may be cut off for a follow-up.
  final bool canInterrupt = false,

  /// Set while the Mac has yet to interrupt its session, as the user asked.
  final DateTime? interruptRequestedAt,

  /// Set while it stands stopped because the user stopped it.
  final DateTime? stoppedByUserAt,

  /// Set while it stands stopped because the user took it back from a session
  /// that had yet to read it.
  final DateTime? takenBackAt,

  /// Set exactly when [status] is blocked.
  final FeedbackBlock? block,

  /// Its turn for a session, from 0, as the service orders them; null while no
  /// session is coming for it as it stands.
  final int? queuePosition,

  /// Set while it is a campaign update that waits for a session.
  final UpdateTurn? updateTurn,

  /// Set while a session has it that was at work on something else when it
  /// was given this.
  final SharedFeedbackSession? sharedSession,

  /// The session that holds one of the factory's bays for it; null while none does.
  final String? baySession,

  /// Since when that session has its bay.
  final DateTime? bayHeldSince,

  /// What keeps it from going on, when that is an answer of the user's other than
  /// to a review. Its session then holds no bay.
  final AnswerWait? answerWait,

  /// When its session committed it and ended, leaving the rest to the factory.
  final DateTime? shippedAt,

  /// Set once a release train has put what was shipped on main.
  final LandedShipment? landed,

  /// Set from when the factory sends a shipped change back until a session
  /// takes it up.
  final FactorySendBack? sentBack,

  /// Set while the factory is not getting on with what was shipped.
  final StuckShipment? stuckShipment,

  /// Set while it is worked on as one with another item, and kept once that
  /// has resolved it.
  final JointWorkLink? joint,

  /// What was said about it since, oldest first.
  final List<FeedbackMessage> conversation = const [],
}) {
  /// The number each message of the user's is known by, in the conversation and
  /// on the time strip, by message id.
  Map<String, int> get messageNumbers => {
    for (final (index, message)
        in conversation.where((message) => message.isFromUser).indexed)
      message.id: index + 1,
  };

  /// What [review] handed over to look at: a build review also keeps the design
  /// it was built from, which is left out.
  List<ReviewPicture> picturesShownAt(FeedbackReview review) {
    if (review.kind == FeedbackReviewKind.design) return review.pictures;
    final Set<String> designFiles = {
      for (final other in reviews)
        if (other.kind == FeedbackReviewKind.design)
          for (final picture in other.pictures) picture.file,
    };
    return [
      for (final picture in review.pictures)
        if (!designFiles.contains(picture.file)) picture,
    ];
  }

  /// Whether the session that has it was at work on something else and has yet
  /// to read it, so that it can be taken back without stopping that session.
  /// The note on each mark, in order; empty for a mark without one.
  /// What a list calls the item: its summary, or its first line.
  String get listName => summary ?? message.split('\n').first;

  List<String> get markNotes => [for (final mark in marks) mark.note];

  bool get isUnreadBySession => sharedSession?.isUnread ?? false;

  /// Whether a campaign filed it to update a repo's list of wins.
  bool get isCampaignUpdate => campaignRepo != null;

  /// Whether no session has it any more and it is not resolved yet.
  /// Nothing more happens until the user does something: a review, a stopped
  /// session, or a shipment the factory keeps failing at.
  bool get waitsOnUser => status.needsUser || stuckShipment != null;

  /// Whether its session has a plan or a token count to show. A blocked item's
  /// last progress is from a session that has ended.
  bool get hasSessionSoFar =>
      block == null &&
      (progress?.plan.isNotEmpty == true || progress?.tokens != null);

  /// Whether the progress panel has anything in it: where a change the factory
  /// has stands is told elsewhere.
  bool get hasProgressToShow => !isWithFactory || hasSessionSoFar;

  bool get isWithFactory =>
      shippedAt != null && status != FeedbackStatus.resolved;

  /// On main, with its session gone: what is left is deploys.
  bool get isLandedByFactory => isWithFactory && isShipmentLanded;

  /// Whether the session on it holds one of the factory's session bays.
  bool get holdsBay => baySession != null;

  /// That session as the holder of a bay; null while none holds one for it.
  BayHolder? get bayHolder => baySession == null
      ? null
      : BayHolder(
          claudeSession: baySession!,
          itemIds: [id],
          since: bayHeldSince ?? startedAt ?? sentAt,
        );

  bool get isShipmentLanded => landed != null;

  /// [platform] without the sender's screen size, which only helps whoever
  /// fixes it.
  String get platformName => platform.replaceFirst(RegExp(r' \d+x\d+$'), '');

  factory fromJson(Map<String, dynamic> json) => ReceivedFeedback(
    id: json['id'] as String,
    app: json['app'] as String,
    message: json['message'] as String,
    earlierMessages: [
      for (final earlier
          in json['earlierMessages'] as List<dynamic>? ?? const [])
        EarlierMessage.fromJson(earlier as Map<String, dynamic>),
    ],
    canEdit: json['canEdit'] as bool? ?? false,
    sentAt: DateTime.parse(json['sentAt'] as String),
    platform: json['platform'] as String,
    campaignRepo: json['campaignRepo'] as String?,
    // Shipped, it has no session: the factory has it until it is resolved.
    status:
        json['isShipping'] == true ||
            (json['status'] == FeedbackStatus.working.name &&
                json['shipment'] != null)
        ? FeedbackStatus.shipping
        : FeedbackStatus.values.namedOr(json['status'], .unknown),
    hasScreenshot: json['hasScreenshot'] as bool,
    hasMarkedScreenshot: json['hasMarkedScreenshot'] as bool? ?? false,
    pictures: [
      for (final picture in json['pictures'] as List<dynamic>? ?? const [])
        FeedbackMessagePicture.fromJson(picture as Map<String, dynamic>),
    ],
    marks: PictureMark.listFromMarkup(json['screenshotMarkup']),
    startedAt: DateTime.tryParse(json['startedAt'] as String? ?? ''),
    resolvedAt: DateTime.tryParse(json['resolvedAt'] as String? ?? ''),
    summary: json['summary'] as String?,
    shortName: json['shortName'] as String?,
    resolution: json['resolution'] as String?,
    changeSummary: json['changeSummary'] as String?,
    hasBeforeScreenshot: json['hasBeforeScreenshot'] as bool? ?? false,
    hasAfterScreenshot: json['hasAfterScreenshot'] as bool? ?? false,
    changeCounts: json['changes'] == null
        ? null
        : FeedbackChangeCounts.fromJson(
            json['changes'] as Map<String, dynamic>,
          ),
    designFirstStep: DesignFirstStep.values.namedOrNull(
      json['designFirstStep'],
    ),
    reviews: (json['reviews'] as List<dynamic>? ?? const []).readEach(
      FeedbackReview.fromJson,
    ),
    questionAskedAt: switch (json['question']) {
      {'answeredAt': String()} => null,
      {'askedAt': final String askedAt} => DateTime.parse(askedAt),
      _ => null,
    },
    shippedScreens: (json['shippedScreens'] as List<dynamic>? ?? const [])
        .readEach(ReviewPicture.fromJson),
    canStop: json['canStop'] as bool? ?? false,
    isUrgent: json['urgent'] as bool? ?? false,
    stoppedForFeedbackId: json['bumpedFor'] as String?,
    stopRequestedAt: DateTime.tryParse(
      json['stopRequestedAt'] as String? ?? '',
    ),
    canInterrupt: json['canInterrupt'] as bool? ?? false,
    interruptRequestedAt: DateTime.tryParse(
      json['interruptRequestedAt'] as String? ?? '',
    ),
    stoppedByUserAt: DateTime.tryParse(
      json['stoppedByUserAt'] as String? ?? '',
    ),
    takenBackAt: DateTime.tryParse(json['takenBackAt'] as String? ?? ''),
    conversation: [
      for (final message in json['conversation'] as List<dynamic>? ?? const [])
        FeedbackMessage.fromJson(message as Map<String, dynamic>),
    ],
    block: json['blockedOn'] == null
        ? null
        : FeedbackBlock.fromJson(json['blockedOn'] as Map<String, dynamic>),
    queuePosition: json['queuePosition'] as int?,
    updateTurn: switch (json['updateTurn']) {
      final Map<String, dynamic> turn => UpdateTurn.fromJson(turn),
      _ => null,
    },
    baySession: json['holdsBay'] == true
        ? json['claudeSession'] as String?
        : null,
    bayHeldSince: DateTime.tryParse(json['bayHeldSince'] as String? ?? ''),
    answerWait: AnswerWait.values.namedOrNull(json['answerWait']),
    shippedAt: json['shippedAt'] == null
        ? null
        : DateTime.parse(json['shippedAt'] as String),
    landed: switch ((json['shipment'] as Map<String, dynamic>?)?['landed']) {
      final Map<String, dynamic> landed => LandedShipment.fromJson(landed),
      _ => null,
    },
    sentBack: json['sentBack'] == null
        ? null
        : FactorySendBack.fromJson(json['sentBack'] as Map<String, dynamic>),
    stuckShipment: switch (json['stuckShipment']) {
      final Map<String, dynamic> stuck => StuckShipment.fromJson(stuck),
      _ => null,
    },
    sharedSession: json['sharedSession'] == null
        ? null
        : SharedFeedbackSession.fromJson(
            json['sharedSession'] as Map<String, dynamic>,
          ),
    joint: json['joint'] == null
        ? null
        : JointWorkLink.fromJson(json['joint'] as Map<String, dynamic>),
    workedInSession: json['workedInSession'] as String?,
    claudeAppSession: json['claudeAppSession'] == null
        ? null
        : ClaudeAppSession.fromJson(
            json['claudeAppSession'] as Map<String, dynamic>,
          ),
    progress: json['progress'] == null
        ? null
        : FeedbackProgress.fromJson(json['progress'] as Map<String, dynamic>),
    pastSessionCount: json['pastSessionCount'] as int? ?? 0,
    sessionTokens: [
      for (final session in json['sessionTokens'] as List<dynamic>? ?? const [])
        SessionTokens.fromJson(session as Map<String, dynamic>),
    ],
  );
}
