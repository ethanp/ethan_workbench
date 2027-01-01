import 'package:collection/collection.dart';

import 'stored_feedback.dart';

/// One stretch in which a session had a bay: from when it was given an item
/// until it ended its work on all it had, so one continued after a wait for the
/// user has a stint on each side of the wait.
class BayStint._({
  required final String claudeSession,
  required final String startedAt,

  /// Null while it still has its bay.
  required var String? endedAt,
  required final List<String> itemIds,
}) {
  /// What each session did with a bay since [since], oldest first.
  static List<BayStint> since(List<StoredFeedback> all, DateTime since) {
    final List<BayStint> turns = [
      for (final feedback in all)
        for (final session in feedback.sessionsOfAllRounds)
          if (session.claudeSession case final claudeSession?
              when !session.isUnread &&
                  !const [
                    'neverBegan',
                    'handedBack',
                    'takenBack',
                  ].contains(session.end))
            BayStint._(
              claudeSession: claudeSession,
              startedAt: session.startedAt,
              endedAt: session.endedAt ?? session.stoppedAt,
              itemIds: [feedback.id],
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
    return [
      for (final stint in stints)
        if (stint.endedAt == null ||
            DateTime.parse(stint.endedAt!).isAfter(since))
          stint,
    ];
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
