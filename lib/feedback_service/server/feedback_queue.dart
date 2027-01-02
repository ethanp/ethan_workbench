import 'package:collection/collection.dart';

import '../../feedback/feedback_status.dart';
import '../../feedback/update_turn.dart';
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

  /// The id of each campaign update that waits to its turn among them, also of
  /// those that may not have a session now and so have no position.
  required final Map<String, UpdateTurn> updateTurns,
}) {
  factory(
    FeedbackBays bays, {

    /// Why no campaign update may start now; null when one may. Those that have
    /// begun go on all the same.
    required String? updateHoldReason,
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
            feedback.openSession?.stopRequestedAt == null)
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

    mergeSort(
      waiting,
      compare: (left, right) {
        final BayTurn turn = turnOf(left);
        final int byTurn = turn.index.compareTo(turnOf(right).index);
        return byTurn != 0 || turn != BayTurn.answered
            ? byTurn
            : left.lastAnsweredAt!.compareTo(right.lastAnsweredAt!);
      },
    );
    final List<StoredFeedback> inOrder = [
      for (final feedback in waiting)
        if (!feedback.isCampaignUpdate ||
            !isUpdateAtWork &&
                (updateHoldReason == null || !feedback.isUpdateYetToBegin))
          feedback,
    ];
    final List<StoredFeedback> waitingUpdates = [
      for (final feedback in waiting)
        if (feedback.isCampaignUpdate) feedback,
    ];
    String reasonToWait(StoredFeedback update) {
      if (isUpdateAtWork) return 'An update already at work goes first.';
      if (updateHoldReason != null && update.isUpdateYetToBegin) {
        return updateHoldReason;
      }
      final Iterable<StoredFeedback> ahead = waiting.takeWhile(
        (other) => other.id != update.id,
      );
      if (ahead.isEmpty) return 'It starts next.';
      return ahead.any((other) => !other.isCampaignUpdate)
          ? 'Your own feedback goes first.'
          : 'Updates start one at a time.';
    }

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
      updateTurns: {
        for (final (int index, StoredFeedback update) in waitingUpdates.indexed)
          update.id: UpdateTurn(
            place: index + 1,
            waitingCount: waitingUpdates.length,
            reason: reasonToWait(update),
          ),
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
