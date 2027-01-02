import 'package:collection/collection.dart';

import '../../feedback/feedback_status.dart';
import 'feedback_standing.dart';
import 'stored_feedback.dart';

/// The queue of all feedback, given oldest first.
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
    List<StoredFeedback> all,
    DateTime now, {

    /// Items that may not have a session now.
    Set<String> heldItemIds = const {},
  }) {
    // One list is updated at a time. An update that asks the user something holds
    // the others up no more than a review does.
    final bool isUpdateAtWork = all.any(
      (feedback) =>
          feedback.isCampaignUpdate &&
          feedback.holdsBay(now) &&
          !feedback.isAskingUser,
    );
    // One the user is being asked about waits for that, and holds nothing up.
    final List<StoredFeedback> waiting = [
      for (final feedback in all)
        if (feedback.statusAt(now) == FeedbackStatus.waiting &&
            feedback.openRouting(now) == null &&
            !(isUpdateAtWork && feedback.isCampaignUpdate) &&
            !heldItemIds.contains(feedback.id))
          feedback,
    ];
    // Urgent items first. Then work the user has looked at, then work a session
    // was stopped in the middle of, before anything new. The
    // updates of campaigns' lists come after all of it.
    int rankOf(StoredFeedback feedback) {
      if (feedback.isUrgentWork(all)) return 0;
      if (feedback.currentRound.reviews.any(
            (review) => review['answeredAt'] != null,
          ) ||
          feedback.unsettledQuestion?.answeredAt != null) {
        return 1;
      }
      if (feedback.bumpedSession != null) return 2;
      return feedback.isCampaignUpdate ? 4 : 3;
    }

    final List<StoredFeedback> inOrder = [...waiting];
    mergeSort(
      inOrder,
      compare: (left, right) => rankOf(left).compareTo(rankOf(right)),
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
