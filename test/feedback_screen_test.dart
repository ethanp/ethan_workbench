import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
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
    progress: FeedbackProgress(
      stage: FeedbackStage.checking,
      step: 'Running workbench tests',
      updatedAt: ago(const Duration(seconds: 20)),
      note: 'The summary now lists the warmup weight. Checking the layout.',
    ),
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

  final openQuestion = <String, Object?>{
    'sessionId': '11111111-1111-1111-1111-111111111111',
    'id': 'question-1',
    'title': 'Redesign the rest timer',
    'askedAt': ago(const Duration(minutes: 3)).toUtc().toIso8601String(),
    'context': '',
    'questions': [
      {
        'question': 'Where should the rest timer go?',
        'header': 'Timer',
        'multiSelect': false,
        'options': [
          {'label': 'Under the list', 'description': 'Always visible'},
          {'label': 'Floating', 'description': 'Drag it out of the way'},
        ],
      },
    ],
  };
  final replyQuestion = <String, Object?>{
    'sessionId': '22222222-2222-2222-2222-222222222222',
    'id': 'question-2',
    'title': 'Fix the totals row',
    'askedAt': ago(const Duration(minutes: 1)).toUtc().toIso8601String(),
    'context': 'The totals row now stays put.',
    'questions': [
      {'question': 'Should I deploy it?', 'options': <Object>[]},
    ],
  };

  final permissionPrompt = <String, Object?>{
    'sessionId': '33333333-3333-3333-3333-333333333333',
    'id': 'question-4',
    'title': 'Clean up old builds',
    'askedAt': ago(const Duration(minutes: 6)).toUtc().toIso8601String(),
    'context': '',
    'questions': [
      {
        'question':
            'Allow this in its session, or turn it down here\n\n'
            'rm -rf Flutter/books/build\ngit -C Flutter/books push',
        'header': 'Permission',
        'multiSelect': false,
        'sessionLink': 'claude://claude.ai/epitaxy/local_3',
        'options': [
          {'label': 'Deny'},
        ],
      },
    ],
  };

  /// Lets the pictures' bytes be decoded, which needs real async work.
  Future<void> decodePictures(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 50));
    for (final element in find.byType(Image).evaluate().toList()) {
      await tester.runAsync(
        () => precacheImage((element.widget as Image).image, element),
      );
    }
    await tester.pump();
  }

  final picturedQuestion = <String, Object?>{
    ...openQuestion,
    'id': 'question-3',
    'title': 'Feedback waiting-',
    'pictures': [
      {'label': 'Under the list', 'prompt': 0, 'option': 'Under the list'},
      {'label': 'Floating', 'prompt': 0, 'option': 'Floating'},
    ],
  };

  for (final (name, screen) in [
    ('iphone14promax', EScreenFixture.ethansIphone),
    ('mac', EScreenFixture.macWindow(width: 1440, height: 900)),
    ('mac-tall', EScreenFixture.macWindow(width: 1255, height: 1200)),
  ]) {
    final bool isPhone = !name.startsWith('mac');

    testWidgets('one tap answers, then the next question shows ($name)', (
      tester,
    ) async {
      final posted = <String>[];
      final List<int> openCounts = await openFeedback(
        tester,
        screen: screen,
        service: sampleFeedbackService(
          received: received,
          questions: [openQuestion, replyQuestion],
          onAnswerPosted: (answer) =>
              posted.add('${answer.url.path} ${answer.body}'),
        ),
      );
      expect(openCounts.last, 5);
      expect(find.text('Needs you · 2'.toUpperCase()), findsOneWidget);
      if (isPhone) {
        await updateScreenshot(tester, 'feedback-questions-$name');
        await tester.tap(find.text('Where should the rest timer go?'));
        await tester.pumpAndSettle();
      }

      await tester.tap(find.text('Floating'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(seconds: 1));

      expect(posted.single, contains('/questions/11111111'));
      expect(
        posted.single,
        contains('"Where should the rest timer go?":"Floating"'),
      );
      expect(openCounts.last, 4);
      expect(find.text('Your answer', findRichText: true), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a permission prompt is shown whole, to turn down ($name)', (
      tester,
    ) async {
      final posted = <String>[];
      await openFeedback(
        tester,
        screen: screen,
        service: sampleFeedbackService(
          received: received,
          questions: [permissionPrompt, openQuestion],
          onAnswerPosted: (answer) => posted.add(answer.body),
        ),
      );
      if (isPhone) {
        await tester.tap(find.textContaining('Permission · rm -rf'));
        await tester.pumpAndSettle();
      }
      expect(
        find.text('rm -rf Flutter/books/build\ngit -C Flutter/books push'),
        findsOneWidget,
      );
      expect(
        find.text('Open session to allow'),
        isPhone ? findsNothing : findsOneWidget,
      );
      expect(find.text('Allow'), findsNothing);
      expect(tester.takeException(), isNull);
      await updateScreenshot(tester, 'feedback-permission-$name');

      await tester.tap(find.text('Deny'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(posted.single, contains('"Deny"'));
    });

    testWidgets('a feedback session\'s question shows its pictures ($name)', (
      tester,
    ) async {
      final posted = <String>[];
      final aboutFeedback = ReceivedFeedback(
        id: '0a1b2c3d-waiting',
        app: 'workouts',
        message: 'The rest timer covers the last set.',
        sentAt: ago(const Duration(hours: 2)),
        platform: 'iOS 430x932',
        hasScreenshot: true,
      );
      await openFeedback(
        tester,
        screen: screen,
        service: sampleFeedbackService(
          received: [aboutFeedback],
          questions: [
            {...picturedQuestion, 'title': 'Feedback 0a1b2c3d'},
          ],
          onAnswerPosted: (answer) => posted.add(answer.body),
        ),
      );
      // The feedback being asked about is listed once, as its question.
      expect(find.text('Claude is on it · 1'.toUpperCase()), findsNothing);
      if (isPhone) {
        await tester.tap(find.textContaining('3 pictures'));
        await tester.pumpAndSettle();
      }
      await decodePictures(tester);
      expect(find.text('Your screenshot'), findsOneWidget);
      expect(find.byType(Image), findsAtLeast(3));
      expect(tester.takeException(), isNull);
      await updateScreenshot(tester, 'feedback-pictures-$name');

      await tester.tap(find.widgetWithText(TextButton, 'Choose').last);
      await tester.pump(const Duration(milliseconds: 50));
      expect(posted.single, contains('"Floating"'));
    });
  }

  testWidgets('an opened item says what its session is doing, and keeps up', (
    tester,
  ) async {
    final shown = [started];
    await openFeedback(
      tester,
      screen: EScreenFixture.ethansIphone,
      service: sampleFeedbackService(received: shown),
    );
    expect(find.text('Checking · Running workbench tests'), findsOneWidget);

    await tester.tap(find.text(started.message));
    await tester.pumpAndSettle();
    expect(find.text('Running workbench tests'), findsOneWidget);
    expect(find.text('Shipping'), findsOneWidget);
    await updateScreenshot(tester, 'progress-iphone');

    shown[0] = ReceivedFeedback(
      id: started.id,
      app: started.app,
      message: started.message,
      sentAt: started.sentAt,
      platform: started.platform,
      hasScreenshot: false,
      startedAt: started.startedAt,
      progress: FeedbackProgress(
        stage: FeedbackStage.shipping,
        step: 'Deploying workbench',
        updatedAt: DateTime.now(),
      ),
    );
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('Deploying workbench'), findsOneWidget);
  });

  testWidgets('the question holding up the most work comes first', (
    tester,
  ) async {
    Map<String, Object?> asked(String id, int minutesAgo, int? stepsHeldUp) => {
      'sessionId': id,
      'id': id,
      'title': id,
      'askedAt': ago(Duration(minutes: minutesAgo)).toUtc().toIso8601String(),
      'questions': [
        {
          'question': 'Go on?',
          'options': <Object>[],
          'stepsHeldUp': ?stepsHeldUp,
        },
      ],
    };
    await openFeedback(
      tester,
      screen: EScreenFixture.ethansIphone,
      service: sampleFeedbackService(
        questions: [
          asked('Unknown', 60, null),
          asked('One step, older', 30, 1),
          asked('One step, newer', 20, 1),
          asked('Four steps', 1, 4),
        ],
      ),
    );
    final List<double> tops = [
      for (final title in [
        'Four steps',
        'One step, older',
        'One step, newer',
        'Unknown',
      ])
        tester.getTopLeft(find.text(title)).dy,
    ];
    expect(tops, [...tops]..sort());
    expect(find.text('4 steps held up'), findsOneWidget);
    expect(find.textContaining('held up'), findsOneWidget);
    await updateScreenshot(tester, 'feedback-order-iphone14promax');
  });

  testWidgets('a very long request is shown to its end', (tester) async {
    final String request = '${'echo line\n' * 8000}rm -rf build';
    await openFeedback(
      tester,
      screen: EScreenFixture.macWindow(width: 1440, height: 900),
      service: sampleFeedbackService(
        questions: [
          {
            ...permissionPrompt,
            'questions': [
              {
                'question': 'Allow this\n\n$request',
                'header': 'Permission',
                'options': [
                  {'label': 'Deny'},
                ],
              },
            ],
          },
        ],
      ),
    );
    expect(find.text(request), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a number key answers on the Mac', (tester) async {
    final posted = <String>[];
    await openFeedback(
      tester,
      screen: EScreenFixture.macWindow(width: 1440, height: 900),
      service: sampleFeedbackService(
        questions: [openQuestion],
        onAnswerPosted: (answer) => posted.add(answer.body),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.pump(const Duration(milliseconds: 50));
    expect(posted.single, contains('"Floating"'));
  });

  testWidgets('a question shows even with no feedback yet', (tester) async {
    await openFeedback(
      tester,
      screen: EScreenFixture.macWindow(width: 1440, height: 900),
      service: sampleFeedbackService(questions: [replyQuestion]),
    );
    expect(find.text('Should I deploy it?'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the phone leads with what is left to do, and opens one', (
    tester,
  ) async {
    final List<int> openCounts = await openFeedback(
      tester,
      screen: EScreenFixture.ethansIphone,
      service: sampleFeedbackService(received: received),
    );
    expect(find.text('Claude is on it · 3'.toUpperCase()), findsOneWidget);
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

      // A resolved row says what was done; the detail has both.
      await tester.tap(find.text(resolvedThisWeek.resolution!));
      await tester.pump();
      expect(find.text(resolvedThisWeek.resolution!), findsNWidgets(2));
      expect(find.text(resolvedThisWeek.message), findsOneWidget);

      await tester.tap(find.text(waitingLongest.message));
      await tester.pump();
      await decodeScreenshot(tester);
      expectNothingElseCutOff(tester);
      await tester.pump(const Duration(seconds: 1));
      await updateScreenshot(tester, 'feedback-mac');
    },
  );

  testWidgets('a resolved item says what was done and pictures the fix', (
    tester,
  ) async {
    final pictured = ReceivedFeedback(
      id: 'resolved-pictured',
      app: 'workouts',
      message: 'The rest timer covers the last set',
      sentAt: ago(const Duration(hours: 2)),
      platform: 'iOS 430x932',
      hasScreenshot: false,
      startedAt: ago(const Duration(hours: 1)),
      resolvedAt: ago(const Duration(minutes: 5)),
      resolution: 'Moved the rest timer under the list.',
      hasBeforeScreenshot: true,
      hasAfterScreenshot: true,
    );
    await openFeedback(
      tester,
      screen: EScreenFixture.ethansIphone,
      service: sampleFeedbackService(received: [pictured]),
    );
    await tester.tap(find.text(pictured.resolution!));
    await tester.pumpAndSettle();
    await decodePictures(tester);
    expect(find.text('BEFORE'), findsOneWidget);
    expect(find.text('AFTER'), findsOneWidget);
    expectNothingElseCutOff(tester);
    await updateScreenshot(tester, 'feedback-resolved-iphone14promax');

    await tester.tap(find.byType(Image).last);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, 'After'), findsOneWidget);
  });

  testWidgets('the narrowest two-pane window cuts nothing off', (tester) async {
    await openFeedback(
      tester,
      screen: EScreenFixture.macWindow(width: 900, height: 700),
      service: sampleFeedbackService(received: received),
    );
    expectNothingElseCutOff(tester);
  });

  testWidgets('with no question it leads with what Claude is on', (
    tester,
  ) async {
    await openFeedback(
      tester,
      screen: EScreenFixture.ethansIphone,
      service: sampleFeedbackService(received: [started]),
    );
    expect(find.text('Claude is on it · 1'.toUpperCase()), findsOneWidget);
    expect(find.textContaining('NEEDS YOU'), findsNothing);
    expectNothingElseCutOff(tester);
  });

  testWidgets('all done reads as done', (tester) async {
    final List<int> openCounts = await openFeedback(
      tester,
      screen: EScreenFixture.ethansIphone,
      service: sampleFeedbackService(received: [resolvedThisWeek]),
    );
    expect(find.text('Nothing needs you'), findsOneWidget);
    expect(find.text('Resolved'.toUpperCase()), findsAtLeast(1));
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

  testWidgets(
    'feedback sent from Workbench shows without waiting for the poll',
    (tester) async {
      final onServer = <ReceivedFeedback>[];
      final FeedbackService service = sampleFeedbackService(received: onServer);
      final List<int> openCounts = await openFeedback(
        tester,
        screen: EScreenFixture.ethansIphone,
        service: service,
      );
      expect(find.text('No feedback yet'), findsOneWidget);

      onServer.add(waitingLongest);
      await service.deliver(
        AppFeedback.now(message: waitingLongest.message, platform: 'macOS'),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();

      expect(find.text('Claude is on it · 1'.toUpperCase()), findsOneWidget);
      expect(openCounts, [1]);
    },
  );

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
    expect(find.text('Claude is on it · 3'.toUpperCase()), findsOneWidget);
    expect(find.text('Server not answering'), findsNothing);

    isReachable = false;
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    expect(find.text('Claude is on it · 3'.toUpperCase()), findsOneWidget);
    expect(find.text('Server not answering'), findsOneWidget);
  });
}
