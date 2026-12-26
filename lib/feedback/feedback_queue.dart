import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_utils/ethan_utils.dart';

/// Everything the apps have sent, as the work it leaves for Claude Code.
class FeedbackQueue({
  /// Oldest first.
  required final List<ReceivedFeedback> _received,
}) {
  /// What is left to do: in progress first, then waiting, oldest first within
  /// each.
  late final List<ReceivedFeedback> open = [...inProgress, ...waiting];

  late final List<ReceivedFeedback> waiting = _withStatus(
    FeedbackStatus.waiting,
  );
  late final List<ReceivedFeedback> inProgress = _withStatus(
    FeedbackStatus.inProgress,
  );

  /// Latest resolved first.
  late final List<ReceivedFeedback> resolved = _withStatus(
    FeedbackStatus.resolved,
  )..sort((a, b) => b.resolvedAt!.compareTo(a.resolvedAt!));

  /// Every app that sent some.
  Set<String> get apps => {for (final feedback in _received) feedback.app};

  bool get isEmpty => _received.isEmpty;

  /// Null when it is gone from the service.
  ReceivedFeedback? find(String feedbackId) =>
      _received.where((feedback) => feedback.id == feedbackId).firstOrNull;

  /// The item that keeps a session from starting on [feedback], when one does.
  ReceivedFeedback? blockerOf(ReceivedFeedback feedback) {
    final FeedbackBlock? block = feedback.block;
    return block == null ? null : find(block.blockerId);
  }

  /// The feedback the asking session was opened for, when it was.
  ReceivedFeedback? askedAbout(OpenQuestion question) {
    final String? idStart = question.feedbackIdStart;
    if (idStart == null) return null;
    return _received
        .where((feedback) => feedback.id.startsWith(idStart))
        .firstOrNull;
  }

  List<ReceivedFeedback> _withStatus(FeedbackStatus status) =>
      _received.whereL((feedback) => feedback.status == status);
}
