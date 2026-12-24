import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/feedback/feedback_screen.dart';

import 'support/feedback_service_sample.dart';
import 'support/projects_screen_sample.dart';

/// The Feedback tab on the phone and on the Mac.
void main() {
  setUpAll(ETheme.loadAssetsForWidgetTests);

  final DateTime now = DateTime.now();
  DateTime ago(Duration duration) => now.subtract(duration);

  final waitingLongest = ReceivedFeedback(
    id: 'waiting-longest',
    app: 'workouts',
    message:
        'The rest timer covers the last set when the list is long, so I have '
        'to scroll to log it. Move it under the list or let me drag it away.',
    sentAt: ago(const Duration(days: 2, hours: 3)),
    platform: 'iOS 430x932',
    hasScreenshot: true,
  );
  final waitingScreenshotOnly = ReceivedFeedback(
    id: 'waiting-screenshot-only',
    app: 'books',
    message: '',
    sentAt: ago(const Duration(hours: 5)),
    platform: 'iOS 430x932',
    hasScreenshot: true,
  );
  final started = ReceivedFeedback(
    id: 'started',
    app: 'workouts',
    message: 'Show the warmup weight in the summary',
    sentAt: ago(const Duration(hours: 7)),
    platform: 'macOS 1440x900',
    hasScreenshot: false,
    startedAt: ago(const Duration(minutes: 12)),
  );
  final resolvedThisWeek = ReceivedFeedback(
    id: 'resolved-this-week',
    app: 'finances',
    message: 'Totals row should stay visible while scrolling',
    sentAt: ago(const Duration(days: 4)),
    platform: 'macOS 1440x900',
    hasScreenshot: false,
    startedAt: ago(const Duration(days: 3)),
    resolvedAt: ago(const Duration(days: 3)),
    resolution: 'Pinned the totals row to the bottom of the table.',
  );
  final resolvedLastMonth = ReceivedFeedback(
    id: 'resolved-last-month',
    app: 'health',
    message: 'Dates are cut off',
    sentAt: ago(const Duration(days: 31)),
    platform: 'iOS 430x932',
    hasScreenshot: false,
    resolvedAt: ago(const Duration(days: 30)),
    resolution: 'Shortened the dates.',
  );
  final received = [
    resolvedLastMonth,
    resolvedThisWeek,
    waitingLongest,
    started,
    waitingScreenshotOnly,
  ];

  Future<List<int>> openFeedback(
    WidgetTester tester, {
    required EScreenFixture screen,
    required FeedbackService service,
  }) async {
    screen.apply(tester);
    final SampleCheckouts checkouts = (await tester.runAsync(
      SampleCheckouts.create,
    ))!;
    addTearDown(checkouts.delete);
    final openCounts = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: ETheme.material3Dark,
        debugShowCheckedModeBanner: false,
        home: FeedbackScreen(
          service: service,
          trigger: sampleDeployTrigger(checkouts.projects),
          onOpenCountChanged: openCounts.add,
        ),
      ),
    );
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    if (find.byType(RawImage).evaluate().isNotEmpty) {
      await checkouts.precacheIcons(tester);
    }
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    return openCounts;
  }

  Future<void> decodeScreenshot(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 50));
    final Finder images = find.byWidgetPredicate(
      (widget) => widget is Image && widget.fit == BoxFit.contain,
    );
    await tester.runAsync(
      () => precacheImage(
        tester.widget<Image>(images).image,
        tester.element(images),
      ),
    );
    await tester.pump();
  }

  /// A long message is meant to end in an ellipsis in the list.
  void expectNothingElseCutOff(WidgetTester tester) {
    expect(tester.takeException(), isNull);
    expect([
      for (final RenderParagraph paragraph in tester.renderObjectList(
        find.byType(RichText),
      ))
        if (paragraph.didExceedMaxLines &&
            paragraph.text.toPlainText() != waitingLongest.message)
          paragraph.text.toPlainText(),
    ], isEmpty);
  }

  /// Times change by the hour, so a picture is written with
  /// `--update-goldens` and never compared.
  Future<void> updateScreenshot(WidgetTester tester, String name) async {
    if (!autoUpdateGoldenFiles) return;
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../screenshots/$name.png'),
    );
  }

  testWidgets('the phone leads with what is left to do, and opens one', (
    tester,
  ) async {
    final List<int> openCounts = await openFeedback(
      tester,
      screen: EScreenFixture.ethansIphone,
      service: sampleFeedbackService(received: received),
    );
    expect(find.text('2 waiting'), findsOneWidget);
    expect(
      find.text('1 in progress · 1 resolved in the past 7 days'),
      findsOneWidget,
    );
    expect(openCounts, [3]);
    expect(
      tester.getTopLeft(find.text(started.message)).dy,
      lessThan(tester.getTopLeft(find.text(waitingLongest.message)).dy),
    );
    expect(
      tester.getTopLeft(find.text(waitingLongest.message)).dy,
      lessThan(tester.getTopLeft(find.text('Screenshot only')).dy),
    );
    expectNothingElseCutOff(tester);
    await updateScreenshot(tester, 'feedback-iphone14promax');

    await tester.tap(find.text(waitingLongest.message));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await decodeScreenshot(tester);
    expect(find.text('iOS 430x932'), findsOneWidget);
    expectNothingElseCutOff(tester);
    await updateScreenshot(tester, 'feedback-detail-iphone14promax');
  });

  testWidgets(
    'the Mac shows the first in the queue until another is selected',
    (tester) async {
      await openFeedback(
        tester,
        screen: EScreenFixture.macWindow(width: 1440, height: 900),
        service: sampleFeedbackService(received: received),
      );
      expect(find.text(started.message), findsNWidgets(2));

      await tester.tap(find.text(resolvedThisWeek.message));
      await tester.pump();
      expect(find.text(resolvedThisWeek.resolution!), findsOneWidget);

      await tester.tap(find.text(waitingLongest.message));
      await tester.pump();
      await decodeScreenshot(tester);
      expectNothingElseCutOff(tester);
      await tester.pump(const Duration(seconds: 1));
      await updateScreenshot(tester, 'feedback-mac');
    },
  );

  testWidgets('the narrowest two-pane window cuts nothing off', (tester) async {
    await openFeedback(
      tester,
      screen: EScreenFixture.macWindow(width: 900, height: 700),
      service: sampleFeedbackService(received: received),
    );
    expectNothingElseCutOff(tester);
  });

  testWidgets('with none waiting it leads with what is in progress', (
    tester,
  ) async {
    await openFeedback(
      tester,
      screen: EScreenFixture.ethansIphone,
      service: sampleFeedbackService(received: [started]),
    );
    expect(find.text('1 in progress'), findsOneWidget);
    expect(find.textContaining('None waiting'), findsOneWidget);
    expectNothingElseCutOff(tester);
  });

  testWidgets('all done reads as done', (tester) async {
    final List<int> openCounts = await openFeedback(
      tester,
      screen: EScreenFixture.ethansIphone,
      service: sampleFeedbackService(received: [resolvedThisWeek]),
    );
    expect(find.text('No feedback waiting'), findsOneWidget);
    expect(find.text('None'), findsOneWidget);
    expect(openCounts, isEmpty);
    expectNothingElseCutOff(tester);
  });

  testWidgets('before any feedback it says how to send some', (tester) async {
    await openFeedback(
      tester,
      screen: EScreenFixture.ethansIphone,
      service: sampleFeedbackService(),
    );
    expect(find.text('No feedback yet'), findsOneWidget);
  });

  testWidgets('a server that stops answering keeps the queue and says so', (
    tester,
  ) async {
    var isReachable = false;
    await openFeedback(
      tester,
      screen: EScreenFixture.ethansIphone,
      service: sampleFeedbackService(
        received: received,
        isReachable: () => isReachable,
      ),
    );
    expect(find.text("Can't reach the home server"), findsOneWidget);

    isReachable = true;
    await tester.tap(find.text('Try again'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(find.text('2 waiting'), findsOneWidget);
    expect(find.text('Server not answering'), findsNothing);

    isReachable = false;
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    expect(find.text('2 waiting'), findsOneWidget);
    expect(find.text('Server not answering'), findsOneWidget);
  });
}
