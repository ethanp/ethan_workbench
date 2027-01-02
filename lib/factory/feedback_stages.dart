import '../feedback/feedback_status.dart';
import '../feedback/received_feedback.dart';
import 'factory_pipeline.dart';
import 'factory_report.dart';

/// Which [PipelineStage] each piece of feedback is in. [FactoryPipeline] places
/// its cards by this and the status chips name it, so the two cannot disagree.
class FeedbackStages({
  required final List<ReceivedFeedback> feedback,

  /// Empty when the Mac cannot be reached: nothing then reads as testing, or
  /// waiting to.
  required final List<TestRun> testRuns,
}) {
  /// Null once resolved, and for a status this version does not know unless a
  /// bay or the factory says where the item is. What only the user can move is in
  /// [PipelineStage.waiting], where an answer sends it.
  PipelineStage? stageOf(ReceivedFeedback item) {
    if (item.status == FeedbackStatus.resolved) return null;
    final ReceivedFeedback? lead = leadOf(item);
    if (lead != null) return stageOf(lead);
    if (item.isLandedByFactory) return PipelineStage.deploying;
    if (!item.holdsBay) {
      if (item.answerWait != null) return PipelineStage.waiting;
      if (item.status == FeedbackStatus.waiting ||
          item.status == FeedbackStatus.blocked ||
          item.status.needsUser) {
        return PipelineStage.waiting;
      }
      if (item.isWithFactory) return PipelineStage.merging;
      if (item.status == FeedbackStatus.unknown) return null;
    }
    // One session's test run is all its items'.
    final Iterable<ReceivedFeedback> ofSession = item.holdsBay
        ? feedback.where(
            (other) => other.holdsBay && other.baySession == item.baySession,
          )
        : [item];
    return _stageWith([
      for (final testRun in testRuns)
        if (testRun.feedbackIds.any(
          (start) => ofSession.any((shared) => shared.id.startsWith(start)),
        ))
          testRun,
    ]);
  }

  /// The stage of a session you started on no feedback.
  PipelineStage stageOfOwnSession(String sessionId) =>
      _stageWith(testRuns.where((testRun) => testRun.sessionId == sessionId));

  /// One run that holds a slot is testing, whatever else of the session waits.
  static PipelineStage _stageWith(Iterable<TestRun> sessionRuns) {
    if (sessionRuns.isEmpty) return PipelineStage.working;
    return sessionRuns.every((testRun) => testRun.isWaiting)
        ? PipelineStage.waitingToTest
        : PipelineStage.testing;
  }

  /// The unresolved item [item] is worked as one under, whose card it is on.
  ReceivedFeedback? leadOf(ReceivedFeedback item) => feedback
      .where(
        (other) =>
            other.id == item.joint?.withId &&
            other.status != FeedbackStatus.resolved,
      )
      .firstOrNull;
}
