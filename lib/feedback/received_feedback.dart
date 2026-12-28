import 'feedback_message.dart';

/// Where a piece of feedback stands. The service decides it; nothing here or in
/// an app works it out from the other fields.
enum FeedbackStatus({
  /// Whether nothing more happens until the user does something.
  final bool needsUser = false,
}) {
  /// The next session starts on it.
  waiting(),

  /// Ready for a session, but another item holds the queue: see
  /// [ReceivedFeedback.block].
  blocked(),
  working(),

  /// Its session ended without finishing it, and does not go on by itself.
  stopped(needsUser: true),

  /// The user has a design to pick or a build to approve.
  review(needsUser: true),
  resolved(),
}

/// How far a session has got with a piece of feedback, in the order it works.
enum FeedbackStage() {
  reading,
  fixing,
  checking,
  shipping,
}

/// The steps of feedback the user asked to see designed before it is built. The
/// service decides which one it is at.
enum DesignFirstStep({
  /// Whether it waits for the user rather than for a session.
  final bool isUsers = false,
}) {
  /// A session draws different designs.
  design(),

  /// The user picks one.
  pick(isUsers: true),
  build(),

  /// The user looks at what was built, and lets it ship or asks for changes.
  review(isUsers: true),
  ship(),
}

/// What the session working on feedback last said it was doing.
class const FeedbackProgress({
  required final FeedbackStage stage,

  /// Its current action, such as `Running workbench tests`.
  required final String step,
  required final DateTime updatedAt,

  /// The last thing it said about the work.
  final String? note,
}) {
  factory fromJson(Map<String, dynamic> json) => FeedbackProgress(
    stage: FeedbackStage.values.byName(json['stage'] as String),
    step: json['step'] as String,
    updatedAt: DateTime.parse(json['updatedAt'] as String),
    note: json['note'] as String?,
  );
}

/// Why no session has started on feedback that is ready for one: the service
/// runs one at a time, and another item holds the queue.
class const FeedbackBlock({
  /// The item holding the queue.
  required final String blockerId,

  /// Whether that item waits for the user's review, so nothing moves until
  /// they answer.
  required final bool isAwaitingReview,

  /// How many other blocked items get a session first.
  required final int aheadCount,
}) {
  factory fromJson(Map<String, dynamic> json) => FeedbackBlock(
    blockerId: json['id'] as String,
    isAwaitingReview: json['isAwaitingReview'] as bool,
    aheadCount: json['aheadCount'] as int,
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
  required final DateTime sentAt,

  /// Where it was seen, such as `iOS 430x932`.
  required final String platform,
  required final FeedbackStatus status,
  required final bool hasScreenshot,

  /// Whether a copy with the user's marks drawn on it was sent too.
  final bool hasMarkedScreenshot = false,

  /// The note on each mark, in the marks' numbered order; empty for a mark
  /// without one.
  final List<String> markNotes = const [],

  /// When work on it began, since it was sent or last reopened.
  final DateTime? startedAt,
  final DateTime? resolvedAt,

  /// Null unless a session is on it, or stopped, and has reported.
  final FeedbackProgress? progress,

  /// What was done about it.
  final String? resolution,

  /// [resolution] as one short sentence, for lists. Null on feedback resolved
  /// without one.
  final String? changeSummary,

  /// Pictures of the fix, taken by the session that made it: what was wrong,
  /// and the same view afterwards.
  final bool hasBeforeScreenshot = false,
  final bool hasAfterScreenshot = false,

  /// Null for feedback that is fixed without asking the user first.
  final DesignFirstStep? designFirstStep,

  /// Set exactly when [status] is blocked.
  final FeedbackBlock? block,

  /// What was said about it since, oldest first.
  final List<FeedbackMessage> conversation = const [],
}) {
  /// [platform] without the sender's screen size, which only helps whoever
  /// fixes it.
  String get platformName => platform.replaceFirst(RegExp(r' \d+x\d+$'), '');

  factory fromJson(Map<String, dynamic> json) => ReceivedFeedback(
    id: json['id'] as String,
    app: json['app'] as String,
    message: json['message'] as String,
    sentAt: DateTime.parse(json['sentAt'] as String),
    platform: json['platform'] as String,
    status: FeedbackStatus.values.byName(json['status'] as String),
    hasScreenshot: json['hasScreenshot'] as bool,
    hasMarkedScreenshot: json['hasMarkedScreenshot'] as bool? ?? false,
    markNotes: [
      for (final mark
          in (json['screenshotMarkup'] as Map<String, dynamic>?)?['marks']
                  as List<dynamic>? ??
              const [])
        (mark as Map<String, dynamic>)['note'] as String? ?? '',
    ],
    startedAt: DateTime.tryParse(json['startedAt'] as String? ?? ''),
    resolvedAt: DateTime.tryParse(json['resolvedAt'] as String? ?? ''),
    resolution: json['resolution'] as String?,
    changeSummary: json['changeSummary'] as String?,
    hasBeforeScreenshot: json['hasBeforeScreenshot'] as bool? ?? false,
    hasAfterScreenshot: json['hasAfterScreenshot'] as bool? ?? false,
    designFirstStep: DesignFirstStep.values
        .asNameMap()[json['designFirstStep']],
    conversation: [
      for (final message in json['conversation'] as List<dynamic>? ?? const [])
        FeedbackMessage.fromJson(message as Map<String, dynamic>),
    ],
    block: json['blockedOn'] == null
        ? null
        : FeedbackBlock.fromJson(json['blockedOn'] as Map<String, dynamic>),
    progress: json['progress'] == null
        ? null
        : FeedbackProgress.fromJson(json['progress'] as Map<String, dynamic>),
  );
}
