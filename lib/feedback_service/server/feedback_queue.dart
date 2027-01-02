import 'package:collection/collection.dart';

import '../../feedback/feedback_status.dart';
import '../../session_bays/bay_turn.dart';
import 'feedback_bays.dart';
import 'feedback_standing.dart';
import 'stored_feedback.dart';

/// The queue for a session bay, of all feedback, given oldest first.
class const FeedbackQueue._({
  /// What a new session should take, or null when there is nothing or something
  /// holds the queue.
  required final StoredFeedback? next,

  /// The id of each item held up, to `{ id, isAwaitingReview, aheadCount }`: the
  /// one holding the queue, whether that waits for the user's review, and how
  /// many others get a session first.
  required final Map<String, Map<String, dynamic>> blockedOn,

  /// The id of each item that waits for a session, to its turn, from 0.
  required final Map<String, int> positions,
}) {
  factory(
    FeedbackBays bays, {

    /// Items that may not have a session now.
    Set<String> heldItemIds = const {},
  }) {
    final List<StoredFeedback> all = bays.all;
    final DateTime now = bays.now;
    // One list is updated at a time. An update that asks the user something holds
    // the others up no more than a review does.
    final bool isUpdateAtWork = all.any(
      (feedback) => feedback.isCampaignUpdate && bays.holdsBay(feedback),
    );
    // One the user is being asked about waits for that, and holds nothing up.
    final List<StoredFeedback> waiting = [
      for (final feedback in all)
        if (feedback.statusAt(now) == FeedbackStatus.waiting &&
            feedback.openRouting(now) == null &&
            feedback.openSession?.stopRequestedAt == null &&
            !(isUpdateAtWork && feedback.isCampaignUpdate) &&
            !heldItemIds.contains(feedback.id))
          feedback,
    ];
    BayTurn turnOf(StoredFeedback feedback) {
      if (feedback.isUrgentWork(all)) return BayTurn.urgent;
      if (feedback.lastAnsweredAt != null) return BayTurn.answered;
      if (feedback.bumpedSession != null) return BayTurn.bumped;
      return feedback.isCampaignUpdate
          ? BayTurn.campaignUpdate
          : BayTurn.newWork;
    }

    final List<StoredFeedback> inOrder = [...waiting];
    mergeSort(
      inOrder,
      compare: (left, right) {
        final BayTurn turn = turnOf(left);
        final int byTurn = turn.index.compareTo(turnOf(right).index);
        return byTurn != 0 || turn != BayTurn.answered
            ? byTurn
            : left.lastAnsweredAt!.compareTo(right.lastAnsweredAt!);
      },
    );
    final List<StoredFeedback> holders = [
      for (final feedback in all)
        if (feedback.holdsQueue(now)) feedback,
    ];
    final StoredFeedback? holder =
        holders.firstWhereOrNull(
          (feedback) => feedback.isAwaitingBuildReview,
        ) ??
        holders.firstOrNull;
    return FeedbackQueue._(
      next: holder == null ? inOrder.firstOrNull : null,
      positions: {
        for (final (int position, StoredFeedback queued) in inOrder.indexed)
          queued.id: position,
      },
      blockedOn: {
        if (holder != null)
          for (final (int aheadCount, StoredFeedback held) in inOrder.indexed)
            held.id: {
              'id': holder.id,
              'isAwaitingReview': holder.isAwaitingBuildReview,
              'aheadCount': aheadCount,
            },
      },
    );
  }
}
