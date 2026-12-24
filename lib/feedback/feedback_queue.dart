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

  bool get isEmpty => _received.isEmpty;

  ReceivedFeedback? get latestSent => _received.lastOrNull;

  int get resolvedInPast7Days {
    final DateTime weekAgo = DateTime.now().subtract(const Duration(days: 7));
    return resolved
        .where((feedback) => feedback.resolvedAt!.isAfter(weekAgo))
        .length;
  }

  /// Null when it is gone from the service.
  ReceivedFeedback? find(String feedbackId) =>
      _received.where((feedback) => feedback.id == feedbackId).firstOrNull;

  /// Apps that ever sent feedback, those with the most left to do first.
  late final List<AppFeedbackTally> tallies =
      [
        for (final app in {for (final feedback in _received) feedback.app})
          AppFeedbackTally(
            app: app,
            waiting: _countOf(waiting, app),
            inProgress: _countOf(inProgress, app),
            resolved: _countOf(resolved, app),
          ),
      ]..sort((a, b) {
        final int byOpen = b.open.compareTo(a.open);
        return byOpen != 0 ? byOpen : a.app.compareTo(b.app);
      });

  List<ReceivedFeedback> _withStatus(FeedbackStatus status) =>
      _received.whereL((feedback) => feedback.status == status);

  static int _countOf(List<ReceivedFeedback> feedback, String app) =>
      feedback.where((item) => item.app == app).length;
}

/// How one app's feedback stands.
class const AppFeedbackTally({
  required final String app,
  required final int waiting,
  required final int inProgress,
  required final int resolved,
}) {
  int get open => waiting + inProgress;
}
