import 'feedback_message.dart';
import 'feedback_review.dart';
import 'feedback_status.dart';
import 'received_feedback.dart';
import 'session_progress.dart';

/// A length of time on one of the diary's lanes.
class const DiaryStretch({
  required final SessionActivity activity,
  required final DateTime start,
  required final DateTime end,
});

/// A message of the user's, under the number the conversation gives it too.
class const DiaryMessage({
  required final int number,
  required final FeedbackMessage message,
});

/// All that happened on one piece of feedback, across its sessions: what Claude
/// spent its time on and said, what the user sent and when a session got it,
/// and the time it waited for the user.
class LaneDiary {
  LaneDiary({
    required ReceivedFeedback feedback,
    required List<PastSession> pastSessions,
    required DateTime now,
  }) : end = feedback.resolvedAt ?? now {
    final FeedbackProgress? live = feedback.block == null
        ? feedback.progress
        : null;
    final DateTime liveEnd = feedback.status.isAtWork
        ? now
        : live?.stoppedAt ?? live?.updatedAt ?? now;
    for (final session in pastSessions) {
      _addSession(session.progress, until: session.progress.updatedAt);
    }
    if (live != null) _addSession(live, until: liveEnd);

    for (final review in feedback.reviews) {
      final DateTime? answeredAt =
          review.answeredAt ??
          (feedback.status == FeedbackStatus.review ? now : null);
      if (answeredAt == null) continue;
      reviews.add(review);
      waits.add(
        DiaryStretch(
          activity: SessionActivity.waiting,
          start: review.askedAt,
          end: answeredAt,
        ),
      );
    }
    final DateTime? stoppedAt = live?.stoppedAt;
    if (feedback.status == FeedbackStatus.stopped && stoppedAt != null) {
      waits.add(
        DiaryStretch(
          activity: SessionActivity.waiting,
          start: stoppedAt,
          end: now,
        ),
      );
    }

    final Map<String, int> numbers = feedback.messageNumbers;
    for (final message in feedback.conversation) {
      if (!message.isFromUser) continue;
      messages.add(
        DiaryMessage(number: numbers[message.id]!, message: message),
      );
    }
    sentences.sort((first, second) => first.at.compareTo(second.at));
    isWaitingForUser = waits.any((wait) => wait.end == now);
  }

  /// Now, or when it was resolved.
  final DateTime end;

  /// What the sessions were at.
  final List<DiaryStretch> work = [];

  /// When the user was waited for: on a review, on a dialog, or since a
  /// session stopped.
  final List<DiaryStretch> waits = [];

  /// The reviews that were handed over, answered or open.
  final List<FeedbackReview> reviews = [];
  final List<DiaryMessage> messages = [];

  /// Oldest first.
  final List<SessionSentence> sentences = [];
  final List<DateTime> _sessionStarts = [];

  late final bool isWaitingForUser;

  bool get hasSessionRecord => work.isNotEmpty || sentences.isNotEmpty;

  List<DiaryMessage> get awaitingPickUp => [
    for (final entry in messages)
      if (entry.message.isAwaitingPickUp) entry,
  ];

  /// The first thing Claude said once it began, got a message or got an answer,
  /// which says how it took it, and the last thing it said.
  List<SessionSentence> get turningSentences {
    final List<DateTime> turns = [
      ..._sessionStarts,
      for (final entry in messages) ?entry.message.pickedUpAt,
      for (final review in reviews) ?review.answeredAt,
    ];
    final Set<SessionSentence> turning = {
      for (final turn in turns)
        ?sentences.where((sentence) => !sentence.at.isBefore(turn)).firstOrNull,
      ?sentences.lastOrNull,
    };
    return [
      for (final sentence in sentences)
        if (turning.contains(sentence)) sentence,
    ];
  }

  /// Time on each activity, those with none left out. Waiting on a review and
  /// on a dialog count alike.
  Map<SessionActivity, Duration> get totals {
    final Map<SessionActivity, Duration> totals = {};
    for (final stretch in [...work, ...waits]) {
      totals.update(
        stretch.activity,
        (total) => total + stretch.end.difference(stretch.start),
        ifAbsent: () => stretch.end.difference(stretch.start),
      );
    }
    return {
      for (final activity in SessionActivity.values)
        activity: ?totals[activity],
    };
  }

  void _addSession(FeedbackProgress progress, {required DateTime until}) {
    sentences.addAll(progress.diary);
    final List<ActivitySpan> spans = progress.spans;
    if (spans.isEmpty) return;
    _sessionStarts.add(spans.first.startedAt);
    for (final (index, span) in spans.indexed) {
      final DateTime spanEnd = index + 1 < spans.length
          ? spans[index + 1].startedAt
          : until;
      final stretch = DiaryStretch(
        activity: span.activity.timedAs,
        start: span.startedAt,
        end: spanEnd.isBefore(span.startedAt) ? span.startedAt : spanEnd,
      );
      (span.activity == SessionActivity.waiting ? waits : work).add(stretch);
    }
  }
}
