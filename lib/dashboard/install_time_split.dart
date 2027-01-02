import '../checks/timed_test_run_record.dart';
import '../factory/factory_timeline_record.dart';
import '../feedback/received_feedback.dart';
import 'dashboard_report.dart';

/// Splits the time from a message to its install.
abstract final class InstallTimeSplit() {
  /// How long each part of [item]'s way took, adding up to the whole; empty
  /// until it is resolved, or when it did not ship. [testRuns] are any runs
  /// that may be its own: a run not among them counts as building.
  static Map<InstallTimePart, Duration> of(
    ReceivedFeedback item,
    List<TimedTestRun> testRuns,
  ) {
    final DateTime? resolvedAt = item.resolvedAt;
    final DateTime? shippedAt = item.shippedAt;
    if (resolvedAt == null || shippedAt == null) return const {};
    final List<TimelineSpan> waits = [
      TimelineSpan(from: item.sentAt, to: item.startedAt ?? shippedAt),
      for (final review in item.reviews)
        TimelineSpan(from: review.askedAt, to: review.answeredAt ?? shippedAt),
    ];
    final List<TimelineSpan> tests = [
      for (final run in testRuns)
        if (!run.isForTrain && run.feedbackIds.any(item.id.startsWith))
          TimelineSpan(
            from: run.startedAt.subtract(run.waited),
            to: run.endedAt,
          ),
    ];
    Duration covered(List<TimelineSpan> spans) => TimelineSpan.covered([
      for (final span in spans) ?span.within(item.sentAt, shippedAt),
    ]).fold(Duration.zero, (total, span) => total + span.length);
    final Duration waiting = covered(waits);
    // A test that ran on while the user was asked counts as waiting.
    final Duration waitingOrTesting = covered([...waits, ...tests]);
    return {
      InstallTimePart.waiting: waiting,
      InstallTimePart.building:
          shippedAt.difference(item.sentAt) - waitingOrTesting,
      InstallTimePart.testing: waitingOrTesting - waiting,
      InstallTimePart.shipping: resolvedAt.difference(shippedAt),
    };
  }
}
