import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/factory/release_train.dart';
import 'package:workbench/feedback/feedback_status.dart';
import 'package:workbench/feedback/feedback_timeline.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/feedback/session_progress.dart';
import 'package:workbench/feedback/shipping_progress.dart';
import 'package:workbench/deploy/deploy_queue.dart';

void main() {
  final DateTime sent = DateTime.utc(2026, 1, 1, 12);
  DateTime at(int minute) => sent.add(Duration(minutes: minute));

  ReceivedFeedback handedOver() => ReceivedFeedback(
    id: 'aaaaaaaa',
    app: 'workbench',
    message: 'Merge the cards',
    sentAt: sent,
    platform: 'macOS',
    status: FeedbackStatus.shipping,
    hasScreenshot: false,
    shippedAt: at(10),
    progress: FeedbackProgress(
      step: 'Done',
      // Reported after the hand-over, which ends its part.
      updatedAt: at(12),
      spans: [
        ActivitySpan(activity: SessionActivity.reading, startedAt: at(2)),
        ActivitySpan(activity: SessionActivity.changing, startedAt: at(6)),
      ],
    ),
  );

  ShippingReading readingOf(ReleaseTrain train) => ShippingReading(
    releaseTrain: train,
    deployQueue: const DeployQueue(),
    history: const [],
    readAt: at(20),
  );

  List<(TimeUse, int)> usesOf(ReleaseTrain train) => [
    for (final stretch in FeedbackTimeline(
      feedback: handedOver(),
      pastSessions: const [],
      reading: readingOf(train),
      now: at(20),
    ).stretches)
      (stretch.use, stretch.length.inMinutes),
  ];

  test('a change whose train has not left is waiting for it', () {
    expect(usesOf(const ReleaseTrain(riders: [])), [
      (TimeUse.waitingForSession, 2),
      (TimeUse.reading, 4),
      (TimeUse.changing, 4),
      (TimeUse.waitingForTrain, 10),
    ]);
  });

  test('a change on the train waited until it left, then rode', () {
    final train = ReleaseTrain(
      startedAt: at(15),
      riders: [
        TrainRider(
          feedbackIds: const ['aaaa'],
          queuedAt: at(10),
          isOnTrain: true,
        ),
      ],
    );
    expect(usesOf(train).sublist(3), [
      (TimeUse.waitingForTrain, 5),
      (TimeUse.onTrain, 5),
    ]);
  });
}
