import 'package:collection/collection.dart';

import 'bay_hold.dart';
import 'bay_holder.dart';

/// The factory's session bays: how many there are, who holds them, which are
/// kept while the factory ships, and whether one is open for a session to start
/// or go on in.
///
/// Who holds one is decided by the feedback service alone (`FeedbackBays`), which
/// says so with each item it serves. Everything else gathers that here and asks.
class SessionBays._({
  /// The longest at work first.
  required final List<BayHolder> holders,
  required final List<BayHold> holds,
  required final int limit,
}) {
  /// How many sessions work at once.
  static const usualLimit = 3;

  /// [heldForItems] may name a session once for each of its items.
  factory({
    required Iterable<BayHolder> heldForItems,
    List<BayHold> holds = const [],
    int limit = usualLimit,
  }) {
    final Map<String, List<BayHolder>> bySession = heldForItems.groupListsBy(
      (holder) => holder.claudeSession,
    );
    final List<BayHolder> holders = [
      for (final MapEntry(key: claudeSession, value: its) in bySession.entries)
        BayHolder(
          claudeSession: claudeSession,
          itemIds: [for (final holder in its) ...holder.itemIds],
          since: its.map((holder) => holder.since).nonNulls.minOrNull,
        ),
    ];
    mergeSort(
      holders,
      compare: (left, right) => switch ((left.since, right.since)) {
        (final DateTime left, final DateTime right) => left.compareTo(right),
        (null, null) => 0,
        // One just begun is not timed yet.
        (null, _) => 1,
        (_, null) => -1,
      },
    );
    return SessionBays._(holders: holders, holds: holds, limit: limit);
  }

  int get inUse => holders.length;

  bool isHeldBy(String? claudeSession) =>
      holders.any((holder) => holder.claudeSession == claudeSession);

  /// With [claudeSessions] counted as well. They are seen at work on this Mac
  /// while the service has yet to hear of it, so nothing may start past the limit
  /// on its word alone.
  SessionBays alsoHeldBy(Iterable<String> claudeSessions) => SessionBays(
    heldForItems: [
      ...holders,
      for (final claudeSession in claudeSessions)
        if (!isHeldBy(claudeSession))
          BayHolder(claudeSession: claudeSession, itemIds: const []),
    ],
    holds: holds,
    limit: limit,
  );

  /// Why no session can start or go on, or null while one can. An urgent item
  /// does not leave a bay to what the factory ships.
  String? reasonNoneIsOpen({bool isUrgent = false}) {
    if (inUse >= limit) return 'all $limit bays are busy';
    return isUrgent || inUse < limit - holds.length
        ? null
        : 'the free bay is ${holds.first.caption}';
  }

  /// Why not every bay is empty, as a sentence, or null when all are. One kept
  /// while the factory ships is not empty, though no session is in it.
  String? get reasonNotAllEmpty {
    if (inUse > 0) {
      return inUse == 1 ? '1 bay is in use.' : '$inUse bays are in use.';
    }
    return holds.isEmpty ? null : 'A bay is ${holds.first.caption}.';
  }

  /// How many sessions have to be stopped before one more can have a bay.
  int get tooManyForOneMore => inUse < limit ? 0 : inUse - limit + 1;

  /// When each bay can take a session, soonest first, never before [now]. A busy
  /// one can [doneBy] its holder's time, and the first to free up stays closed
  /// until what the factory ships is [shippedBy].
  List<DateTime> openFrom({
    required DateTime now,
    required DateTime Function(BayHolder holder) doneBy,
    required DateTime Function(BayHold hold) shippedBy,
  }) {
    DateTime laterOf(DateTime first, DateTime second) =>
        first.isAfter(second) ? first : second;
    final List<DateTime> openFrom = [
      for (final holder in holders) laterOf(doneBy(holder), now),
      for (int free = inUse; free < limit; free++) now,
    ]..sort();
    // With more sessions at work than bays, the first to end open none.
    openFrom.removeRange(0, openFrom.length - limit);
    for (final (index, hold) in holds.take(limit).indexed) {
      openFrom[index] = laterOf(openFrom[index], shippedBy(hold));
    }
    return openFrom..sort();
  }
}
