import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'feedback_message.dart';
import 'feedback_status.dart';
import 'received_feedback.dart';
import 'session_progress.dart';
import 'shipping_progress.dart';

/// Where a moment of a piece of feedback's time went, in the order the legend
/// lists them.
enum TimeUse({required final String label, required final Color color}) {
  reading(label: 'Reading', color: EColors.pending),
  changing(label: 'Changing', color: EColors.accentGlow),
  running(label: 'Running', color: EColors.warning),
  shipping(label: 'Shipping', color: EColors.shipping),
  waitingForYou(label: 'Waiting for you', color: Color(0xFFEC6FB0)),
  waitingForSession(
    label: 'Waiting for a session',
    color: EColors.borderStrong,
  ),
  waitingForTrain(label: 'Waiting for the train', color: Color(0xFFB08A5A)),
  onTrain(label: 'On the train', color: Color(0xFF4FD07A)),

  /// Handed to the factory, where nothing says how much of it was waiting.
  withFactory(label: 'With the factory', color: Color(0xFF3F8F6A));

  bool get isClaudeAtWork => index <= shipping.index;

  /// Which one a moment counts as when several cover it: a session's last
  /// activity runs on past a question it asked.
  int get _rank => switch (this) {
    waitingForYou => 0,
    reading || changing || running || shipping => 1,
    waitingForTrain || onTrain || withFactory => 2,
    waitingForSession => 3,
  };

  /// Null for an activity this version does not know.
  static TimeUse? of(SessionActivity activity) => switch (activity) {
    SessionActivity.reading => reading,
    SessionActivity.changing => changing,
    SessionActivity.testing || SessionActivity.running => running,
    SessionActivity.shipping => shipping,
    SessionActivity.waiting => waitingForYou,
    SessionActivity.unknown => null,
  };
}

/// A length of time that went one way.
class const TimeStretch({
  required final TimeUse use,
  required final DateTime start,
  required final DateTime end,
}) {
  Duration get length => end.difference(start);
}

/// A message of the user's, under the number the conversation gives it too.
class const TimelineMessage({
  required final int number,
  required final FeedbackMessage message,
});

/// All that happened on one piece of feedback, across its sessions and the
/// factory, as one run of time with no moment counted twice. Time nothing is
/// known about is left out.
class FeedbackTimeline {
  FeedbackTimeline({
    required ReceivedFeedback feedback,
    required List<PastSession> pastSessions,
    required ShippingReading? reading,
    required DateTime now,
  }) {
    final FeedbackProgress? live = feedback.block == null
        ? feedback.progress
        : null;
    final List<TimeStretch> known = [];
    final List<TokenCounts?> tokensBySession = [];
    for (final session in pastSessions) {
      tokensBySession.add(session.progress.tokens);
      _addSession(
        session.progress,
        until: session.progress.updatedAt,
        to: known,
      );
    }
    if (live != null) {
      tokensBySession.add(live.tokens);
      // A session that has handed its change over is no longer at work on it.
      final DateTime until = feedback.isWithFactory
          ? feedback.shippedAt!
          : feedback.status.isAtWork
          ? now
          : live.stoppedAt ?? live.updatedAt;
      _addSession(live, until: until, to: known);
    }
    final DateTime? firstWorkAt = known
        .map((stretch) => stretch.start)
        .fold<DateTime?>(
          null,
          (first, start) =>
              first == null || start.isBefore(first) ? start : first,
        );
    if (firstWorkAt != null) {
      known.add(
        TimeStretch(
          use: TimeUse.waitingForSession,
          start: feedback.sentAt,
          end: firstWorkAt,
        ),
      );
    }
    for (final review in feedback.reviews) {
      final DateTime? answeredAt =
          review.answeredAt ??
          (feedback.status == FeedbackStatus.review ? now : null);
      if (answeredAt == null) continue;
      known.add(
        TimeStretch(
          use: TimeUse.waitingForYou,
          start: review.askedAt,
          end: answeredAt,
        ),
      );
    }
    if (live?.stoppedAt case final stoppedAt?
        when feedback.status == FeedbackStatus.stopped) {
      known.add(
        TimeStretch(use: TimeUse.waitingForYou, start: stoppedAt, end: now),
      );
    }
    _addFactoryTime(feedback, reading, now: now, to: known);
    stretches = _withoutOverlaps(known);

    final Map<String, int> numbers = feedback.messageNumbers;
    messages = [
      for (final message in feedback.conversation)
        if (message.isFromUser)
          TimelineMessage(number: numbers[message.id]!, message: message),
    ];
    sentences = [
      for (final progress in [
        for (final session in pastSessions) session.progress,
        ?live,
      ])
        ...progress.diary.where((said) => said.summary != ''),
    ]..sort((first, second) => first.at.compareTo(second.at));

    final List<TokenCounts> counted = [
      for (final tokens in tokensBySession) ?tokens,
    ];
    tokens = counted.isEmpty
        ? null
        : counted.reduce((sum, count) => sum + count);
    sessionCount = tokensBySession.length;
    countedSessionCount = counted.length;
  }

  /// In time order, none overlapping another.
  late final List<TimeStretch> stretches;
  late final List<TimelineMessage> messages;

  /// Oldest first.
  late final List<SessionSentence> sentences;

  /// What the sessions that counted theirs used; null when none did.
  late final TokenCounts? tokens;
  late final int sessionCount;
  late final int countedSessionCount;

  /// Whether any session left something to show.
  bool get hasSessionRecord =>
      sentences.isNotEmpty ||
      stretches.any((stretch) => stretch.use.isClaudeAtWork);

  List<TimelineMessage> get awaitingPickUp => [
    for (final entry in messages)
      if (entry.message.isAwaitingPickUp) entry,
  ];

  Duration get workTime => _total((use) => use.isClaudeAtWork);

  Duration timeAs(TimeUse wanted) => _total((use) => use == wanted);

  Duration _total(bool Function(TimeUse use) counts) => stretches
      .where((stretch) => counts(stretch.use))
      .fold(Duration.zero, (sum, stretch) => sum + stretch.length);

  void _addSession(
    FeedbackProgress progress, {
    required DateTime until,
    required List<TimeStretch> to,
  }) {
    final List<ActivitySpan> spans = progress.spans;
    for (final (index, span) in spans.indexed) {
      final TimeUse? use = TimeUse.of(span.activity);
      if (use == null) continue;
      to.add(
        TimeStretch(
          use: use,
          start: span.startedAt,
          end: index + 1 < spans.length ? spans[index + 1].startedAt : until,
        ),
      );
    }
  }

  /// From the hand-over to the factory. Only a change still riding says when its
  /// train left, so waiting and riding are told apart only then.
  void _addFactoryTime(
    ReceivedFeedback feedback,
    ShippingReading? reading, {
    required DateTime now,
    required List<TimeStretch> to,
  }) {
    final DateTime? shippedAt = feedback.shippedAt;
    if (shippedAt == null) return;
    void add(TimeUse use, DateTime start, DateTime end) =>
        to.add(TimeStretch(use: use, start: start, end: end));
    if (!feedback.isWithFactory) {
      if (feedback.resolvedAt case final resolvedAt?) {
        add(TimeUse.withFactory, shippedAt, resolvedAt);
      }
      return;
    }
    if (reading == null || feedback.landed != null) {
      add(TimeUse.withFactory, shippedAt, now);
      return;
    }
    final bool isRiding = reading.releaseTrain.riders.any(
      (rider) =>
          rider.isOnTrain && rider.feedbackIds.any(feedback.id.startsWith),
    );
    final DateTime? leftAt = isRiding ? reading.releaseTrain.startedAt : null;
    if (leftAt == null) {
      add(TimeUse.waitingForTrain, shippedAt, now);
      return;
    }
    final DateTime boardedAt = leftAt.isBefore(shippedAt) ? shippedAt : leftAt;
    add(TimeUse.waitingForTrain, shippedAt, boardedAt);
    add(TimeUse.onTrain, boardedAt, now);
  }

  /// Cuts time at every start and end, gives each piece to the highest-ranked
  /// stretch over it, and joins pieces that went the same way.
  List<TimeStretch> _withoutOverlaps(List<TimeStretch> known) {
    final List<DateTime> cuts = {
      for (final stretch in known) ...[stretch.start, stretch.end],
    }.toList()..sort();
    final List<TimeStretch> pieces = [];
    for (var index = 0; index + 1 < cuts.length; index++) {
      final DateTime start = cuts[index];
      final DateTime end = cuts[index + 1];
      // The same moment can be cut twice, once in UTC and once in local time.
      if (!end.isAfter(start)) continue;
      TimeUse? use;
      for (final stretch in known) {
        if (stretch.start.isAfter(start) || stretch.end.isBefore(end)) continue;
        if (use == null || stretch.use._rank < use._rank) use = stretch.use;
      }
      if (use == null) continue;
      if (pieces.lastOrNull case final last?
          when last.use == use && last.end.isAtSameMomentAs(start)) {
        pieces.last = TimeStretch(use: use, start: last.start, end: end);
      } else {
        pieces.add(TimeStretch(use: use, start: start, end: end));
      }
    }
    return pieces;
  }
}
