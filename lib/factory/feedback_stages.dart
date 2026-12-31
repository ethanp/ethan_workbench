import '../feedback/feedback_status.dart';
import '../feedback/received_feedback.dart';
import 'factory_pipeline.dart';
import 'factory_report.dart';

/// Which [PipelineStage] each piece of feedback is in. [FactoryPipeline] places
/// its cards by this and the status chips name it, so the two cannot disagree.
class FeedbackStages({
  required final List<ReceivedFeedback> feedback,

  /// Empty when the Mac cannot be reached: nothing then reads as testing.
  required final List<TestRun> testRuns,
}) {
  /// Null once resolved. What only the user can move is in
  /// [PipelineStage.waiting], where an answer sends it.
  PipelineStage? stageOf(ReceivedFeedback item) {
    if (item.status == FeedbackStatus.resolved) return null;
    final ReceivedFeedback? lead = leadOf(item);
    if (lead != null) return stageOf(lead);
    if (item.isLandedByFactory) return PipelineStage.deploying;
    if (!item.holdsBay) {
      if (item.status == FeedbackStatus.waiting ||
          item.status == FeedbackStatus.blocked ||
          item.status.needsUser) {
        return PipelineStage.waiting;
      }
      if (item.isWithFactory) return PipelineStage.merging;
    }
    // One session's test run is all its items'.
    final Iterable<ReceivedFeedback> ofSession = item.holdsBay
        ? feedback.where(
            (other) => other.holdsBay && other.baySession == item.baySession,
          )
        : [item];
    return ofSession.any((shared) => testRunOf(shared) != null)
        ? PipelineStage.testing
        : PipelineStage.working;
  }

  /// The unresolved item [item] is worked as one under, whose card it is on.
  ReceivedFeedback? leadOf(ReceivedFeedback item) => feedback
      .where(
        (other) =>
            other.id == item.joint?.withId &&
            other.status != FeedbackStatus.resolved,
      )
      .firstOrNull;

  /// The item's test run, one that holds a slot before one that waits.
  TestRun? testRunOf(ReceivedFeedback item) {
    final List<TestRun> ofItem = [
      for (final testRun in testRuns)
        if (testRun.feedbackIds.any((start) => item.id.startsWith(start)))
          testRun,
    ];
    return ofItem.where((testRun) => !testRun.isWaiting).firstOrNull ??
        ofItem.firstOrNull;
  }
}
