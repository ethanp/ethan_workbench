import 'package:collection/collection.dart';

import '../../feedback/feedback_status.dart';
import '../../session_bays/answer_wait.dart';
import '../../session_bays/bay_holder.dart';
import '../../session_bays/session_bays.dart';
import 'bay_stint.dart';
import 'feedback_standing.dart';
import 'stored_feedback.dart';

/// Decides which sessions hold one of the factory's session bays. Nothing else
/// does: the service serves the answer with each item, and the session starter,
/// the queue and the apps go by it.
///
/// A session holds its bay from when it is given an item until it has shipped
/// all it was given, asks the user something or stops. Once the user has
/// answered, it holds none until the session starter gives it one. An answer
/// given in the session itself cannot be held back: that session holds a bay
/// again at once, however many do.
class FeedbackBays({
  required final List<StoredFeedback> all,
  required final DateTime now,

  /// When each session at a permission prompt or plan asked, by its full id.
  /// Only the prompt's hook tells of it, so no item says so.
  final Map<String, String> promptedAt = const {},
}) {
  /// What each session waits for, by its short id, of those that wait. One that
  /// asks about one item goes on with none of them.
  late final Map<String, AnswerWait> _waitBySession = () {
    final Map<String, AnswerWait> waits = {};
    for (final feedback in all) {
      final FeedbackSession? session = feedback.openSession;
      final String? claudeSession = session?.claudeSession;
      if (claudeSession == null || waits[claudeSession] == AnswerWait.user) {
        continue;
      }
      final AnswerWait? wait = _promptOf(claudeSession) != null
          ? AnswerWait.user
          : feedback.sessionWait;
      if (wait != null) waits[claudeSession] = wait;
    }
    return waits;
  }();

  String? _promptOf(String claudeSession) => promptedAt.entries
      .firstWhereOrNull((prompt) => prompt.key.startsWith(claudeSession))
      ?.value;

  /// Whether the session on [feedback] holds a bay, for it among others.
  bool holdsBay(StoredFeedback feedback) {
    final String? claudeSession = feedback.openSession?.claudeSession;
    return claudeSession != null &&
        feedback.statusAt(now) == FeedbackStatus.working &&
        !_waitBySession.containsKey(claudeSession);
  }

  /// What keeps [feedback] from going on, when that is an answer of the user's:
  /// one still to give, or one given whose session has no bay yet. An open review
  /// is its status instead.
  AnswerWait? answerWaitOf(StoredFeedback feedback) {
    if (feedback.openSession?.claudeSession case final claudeSession?) {
      return _waitBySession[claudeSession];
    }
    return feedback.goesOnFromAnsweredReview(now) ? AnswerWait.bay : null;
  }

  late final SessionBays bays = SessionBays(
    heldForItems: [
      for (final feedback in all)
        if (holdsBay(feedback))
          BayHolder(
            claudeSession: feedback.openSession!.claudeSession!,
            itemIds: [feedback.id],
            since: heldSince(feedback),
          ),
    ],
  );

  /// When the session on [feedback] got the bay it holds; null when it holds
  /// none.
  DateTime? heldSince(StoredFeedback feedback) {
    if (!holdsBay(feedback)) return null;
    final FeedbackSession session = feedback.openSession!;
    return DateTime.parse(
      _openStints[session.claudeSession]?.startedAt ?? session.startedAt,
    );
  }

  late final Map<String, BayStint> _openStints = {
    for (final stint in _stintsOf({
      for (final feedback in all)
        if (holdsBay(feedback)) feedback.openSession!.claudeSession!,
    }))
      if (stint.endedAt == null) stint.claudeSession: stint,
  };

  /// What each session did with a bay since [since], oldest first.
  List<BayStint> stintsSince(DateTime since) => [
    for (final stint in _stintsOf(null))
      if (stint.endedAt == null ||
          DateTime.parse(stint.endedAt!).isAfter(since))
        stint,
  ];

  /// Those of [claudeSessions], or of every session.
  List<BayStint> _stintsOf(Set<String>? claudeSessions) =>
      BayStint.of(all, claudeSessions: claudeSessions, promptedAtOf: _promptOf);
}
