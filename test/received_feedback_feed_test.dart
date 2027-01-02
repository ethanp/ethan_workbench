import 'package:ethan_sync/ethan_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/feedback/received_feedback_feed.dart';

import 'support/feedback_service_sample.dart';

void main() {
  void noteChange() {}

  testWidgets('a server that answers again starts a new grace period', (
    tester,
  ) async {
    var isReachable = false;
    final feed = ReceivedFeedbackFeed(
      sampleFeedbackService(isReachable: () => isReachable),
    );
    addTearDown(feed.dispose);
    feed.addListener(noteChange);

    await tester.pump(const Duration(seconds: 100));
    expect(feed.loadError, isA<FeedbackServiceUnreachable>());
    expect(feed.lastingLoadError, isNull);

    isReachable = true;
    await tester.pump(const Duration(seconds: 10));
    expect(feed.loadError, isNull);

    isReachable = false;
    await tester.pump(const Duration(seconds: 100));
    expect(feed.lastingLoadError, isNull);
    await tester.pump(const Duration(seconds: 30));
    expect(feed.lastingLoadError, isA<FeedbackServiceUnreachable>());

    isReachable = true;
    await tester.pump(const Duration(seconds: 10));
    expect(feed.lastingLoadError, isNull);
    feed.removeListener(noteChange);
  });

  testWidgets('an hour without loads does not use up the grace period', (
    tester,
  ) async {
    final feed = ReceivedFeedbackFeed(
      sampleFeedbackService(isReachable: () => false),
    );
    addTearDown(feed.dispose);
    feed.addListener(noteChange);
    await tester.pump(const Duration(seconds: 20));
    feed.removeListener(noteChange);
    await tester.pump(const Duration(hours: 1));

    feed.addListener(noteChange);
    await tester.pump(const Duration(seconds: 100));
    expect(feed.loadError, isA<FeedbackServiceUnreachable>());
    expect(feed.lastingLoadError, isNull);
    await tester.pump(const Duration(seconds: 30));
    expect(feed.lastingLoadError, isA<FeedbackServiceUnreachable>());
    feed.removeListener(noteChange);
  });
}
