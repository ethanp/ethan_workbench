import 'package:collection/collection.dart';

import 'stored_feedback.dart';

/// One stretch in which a session had a bay: from when it was given an item, or
/// a bay to go on with the user's answer, until it ended its work on all it had
/// or asked the user something.
class BayStint._({
  required final String claudeSession,
  required final String startedAt,

  /// Null while it still has its bay.
  required var String? endedAt,
  required final List<String> itemIds,
}) {
  /// What the sessions did with a bay, oldest first: [claudeSessions], or every
  /// one. [promptedAtOf] is since when a session stands at a permission prompt or
  /// plan, which is known only while it does.
  static List<BayStint> of(
    List<StoredFeedback> all, {
    required Set<String>? claudeSessions,
    required String? Function(String claudeSession) promptedAtOf,
  }) {
    final List<(FeedbackSession, String)> turnsOnItems = [
      for (final feedback in all)
        for (final session in feedback.sessionsOfAllRounds)
          if (session.claudeSession != null &&
              (claudeSessions?.contains(session.claudeSession) ?? true) &&
              !session.isUnread &&
              !const [
                'neverBegan',
                'handedBack',
                'takenBack',
              ].contains(session.end))
            (session, feedback.id),
    ];
    // A session asks about one of its items and waits with all of them.
    final Map<String, List<AnswerPause>> pausesBySession = {};
    for (final (session, _) in turnsOnItems) {
      pausesBySession
          .putIfAbsent(
            session.claudeSession!,
            () => [
              if (promptedAtOf(session.claudeSession!) case final promptedAt?)
                AnswerPause(from: promptedAt),
            ],
          )
          .addAll(session.answerPauses);
    }
    final List<BayStint> turns = [
      for (final (session, itemId) in turnsOnItems)
        ..._withoutPauses(
          session,
          itemId,
          pausesBySession[session.claudeSession!]!,
        ),
    ];
    mergeSort(
      turns,
      compare: (left, right) => left.startedAt.compareTo(right.startedAt),
    );
    final List<BayStint> stints = [];
    final Map<String, BayStint> latestOf = {};
    for (final turn in turns) {
      final BayStint? latest = latestOf[turn.claudeSession];
      if (latest != null && latest._isStillOnAt(turn.startedAt)) {
        latest._takeOn(turn);
        continue;
      }
      stints.add(turn);
      latestOf[turn.claudeSession] = turn;
    }
    return stints;
  }

  static List<BayStint> _withoutPauses(
    FeedbackSession session,
    String itemId,
    List<AnswerPause> pauses,
  ) {
    final String? end = session.endedAt ?? session.stoppedAt;
    final List<BayStint> stretches = [];
    String? from = session.startedAt;
    void addUntil(String? until) {
      if (until != null && until.compareTo(from!) <= 0) return;
      stretches.add(
        BayStint._(
          claudeSession: session.claudeSession!,
          startedAt: from!,
          endedAt: until,
          itemIds: [itemId],
        ),
      );
    }

    for (final pause in pauses.sortedBy((pause) => pause.from)) {
      if (end != null && pause.from.compareTo(end) >= 0) break;
      addUntil(pause.from);
      if (pause.until == null) return stretches;
      if (pause.until!.compareTo(from!) > 0) from = pause.until;
    }
    addUntil(end);
    return stretches;
  }

  bool _isStillOnAt(String time) =>
      endedAt == null || time.compareTo(endedAt!) <= 0;

  void _takeOn(BayStint turn) {
    if (!itemIds.contains(turn.itemIds.single)) {
      itemIds.add(turn.itemIds.single);
    }
    if (endedAt == null) return;
    if (turn.endedAt == null || turn.endedAt!.compareTo(endedAt!) > 0) {
      endedAt = turn.endedAt;
    }
  }

  Map<String, dynamic> toJson() => {
    'claudeSession': claudeSession,
    'itemIds': itemIds,
    'startedAt': startedAt,
    'endedAt': ?endedAt,
  };
}
