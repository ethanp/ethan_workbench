import 'package:ethan_utils/ethan_utils.dart';

import '../factory/factory_pipeline.dart';
import '../factory/factory_report.dart';
import '../factory/feedback_stages.dart';
import 'feedback_status.dart';
import 'joint_work.dart';
import 'open_question.dart';
import 'received_feedback.dart';

/// Everything the apps have sent, as the work it leaves for Claude Code.
class FeedbackQueue({
  /// Oldest first.
  required final List<ReceivedFeedback> _received,
  final List<TestRun> _testRuns = const [],
}) {
  late final FeedbackStages _stages = FeedbackStages(
    feedback: _received,
    testRuns: _testRuns,
  );

  /// The Factory stage [feedback] is in; see [FeedbackStages.stageOf] for when null.
  PipelineStage? stageOf(ReceivedFeedback feedback) =>
      _stages.stageOf(feedback);

  /// What is left to do, oldest first within each status.
  late final List<ReceivedFeedback> open = [
    for (final status in const [
      FeedbackStatus.review,
      FeedbackStatus.stopped,
      FeedbackStatus.working,
      FeedbackStatus.shipping,
      FeedbackStatus.waiting,
      FeedbackStatus.blocked,
      FeedbackStatus.unknown,
    ])
      ..._withStatus(status),
  ];

  /// Latest resolved first.
  late final List<ReceivedFeedback> resolved = _withStatus(
    FeedbackStatus.resolved,
  )..sort((a, b) => b.resolvedAt!.compareTo(a.resolvedAt!));

  bool get isEmpty => _received.isEmpty;

  /// Null when it is gone from the service.
  ReceivedFeedback? find(String feedbackId) =>
      _received.where((feedback) => feedback.id == feedbackId).firstOrNull;

  /// The item that keeps a session from starting on [feedback], when one does.
  ReceivedFeedback? blockerOf(ReceivedFeedback feedback) {
    final FeedbackBlock? block = feedback.block;
    return block == null ? null : find(block.blockerId);
  }

  /// What [feedback] was recorded to wait for, by id; one gone from the service
  /// is left out.
  Map<String, ReceivedFeedback> recordedBlockersOf(ReceivedFeedback feedback) =>
      {
        for (final blocker in feedback.block?.recorded ?? const [])
          blocker.feedbackId: ?find(blocker.feedbackId),
      };

  /// The items [feedback] could be blocked on.
  List<ReceivedFeedback> blockCandidatesFor(ReceivedFeedback feedback) {
    final List<String> blockedOnIds =
        feedback.block?.openRecordedIds ?? const [];
    return open.whereL(
      (other) => other.id != feedback.id && !blockedOnIds.contains(other.id),
    );
  }

  /// The other item of the session that has [feedback], when it was already at
  /// work when given it.
  ReceivedFeedback? sessionmateOf(ReceivedFeedback feedback) {
    final SharedFeedbackSession? shared = feedback.sharedSession;
    return shared == null ? null : find(shared.feedbackId);
  }

  /// The unresolved items worked as one under [feedback], oldest first.
  List<ReceivedFeedback> joinedTo(ReceivedFeedback feedback) =>
      _received.whereL(
        (other) =>
            other.status != FeedbackStatus.resolved &&
            other.joint?.withId == feedback.id,
      );

  /// The work [feedback] is part of, when it is worked as one with others.
  JointWork? jointWorkOf(ReceivedFeedback feedback) {
    final String? leadId = feedback.status == FeedbackStatus.resolved
        ? null
        : feedback.joint?.withId;
    final ReceivedFeedback? lead = leadId == null ? feedback : find(leadId);
    if (lead == null) return null;
    final List<ReceivedFeedback> joined = joinedTo(lead);
    return joined.isEmpty ? null : JointWork(lead: lead, joined: joined);
  }

  /// The feedback the asking session was opened for, when it was.
  ReceivedFeedback? askedAbout(OpenQuestion question) {
    final String? idStart = question.feedbackIdStart;
    if (idStart == null) return null;
    return _received
        .where((feedback) => feedback.id.startsWith(idStart))
        .firstOrNull;
  }

  /// Without the updates of campaigns' lists, which come every day: the
  /// campaign shows how those stand.
  List<ReceivedFeedback> _withStatus(FeedbackStatus status) => _received.whereL(
    (feedback) => feedback.status == status && !feedback.isCampaignUpdate,
  );
}
