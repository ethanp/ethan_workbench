import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:workbench/session_bays/answer_wait.dart';
import 'package:workbench/feedback/open_session_button.dart';
import 'package:workbench/feedback/claude_app_session.dart';
import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/hand_over/held_checkout.dart';
import 'package:workbench/factory/factory_report.dart';
import 'package:workbench/feedback/inbox_list.dart';
import 'package:workbench/feedback/feedback_status_chip.dart';
import 'package:workbench/feedback/changed_lines_button.dart';
import 'package:workbench/feedback/time_strip.dart';
import 'package:workbench/feedback/live_train.dart';
import 'package:workbench/feedback/feedback_before_after.dart';
import 'package:workbench/feedback/feedback_conversation_panel.dart';
import 'package:workbench/feedback/feedback_message.dart';
import 'package:workbench/feedback/feedback_review.dart';
import 'package:workbench/feedback/feedback_changes.dart';
import 'package:workbench/feedback/feedback_screen.dart';
import 'package:workbench/feedback/feedback_status.dart';
import 'package:workbench/feedback/feedback_status_appearance.dart';
import 'package:workbench/feedback/follow_up_composer.dart';
import 'package:workbench/feedback/annotated_picture.dart';
import 'package:workbench/feedback/picture_mark.dart';
import 'package:workbench/feedback/question_picture.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/feedback/received_feedback_feed.dart';
import 'package:workbench/feedback/remembered_sync_apps.dart';
import 'package:workbench/feedback/session_progress.dart';
import 'package:workbench/projects/project_app_icon_tile.dart';

import 'support/feedback_service_sample.dart';
import 'support/projects_screen_sample.dart';
import 'support/screens_drawn_this_run.dart';
import 'support/wait_until.dart';

import 'package:workbench/feedback/design_first_step.dart';
import 'package:workbench/version_skew/version_skew_watch.dart';
import 'package:workbench/version_skew/workbench_version.dart';

/// The Feedback tab on the phone and on the Mac.
/// Sends without touching the disk, which a widget test's fake clock stalls.
class _InstantOutbox(final FeedbackService _service) implements FeedbackOutbox {
  @override
  Future<FeedbackDelivery> send(OutgoingFeedback feedback) async {
    await _service.deliver(feedback);
    return FeedbackDelivery.delivered;
  }

  @override
  Future<void> deliverWaiting() async {}
}

/// The heading of a Factory stage's section of the inbox.
final _stageHeading = RegExp(
  r'^(Waiting|Working|Testing|Merging|Deploying) \d+$',
);

/// How many items the stage sections on screen say they hold.
int _itemsUnderWay(WidgetTester tester) => [
  for (final heading in tester.widgetList<Text>(
    find.textContaining(_stageHeading),
  ))
    int.parse(heading.data!.split(' ').last),
].fold(0, (total, count) => total + count);

void main() {
  setUpAll(
    autoUpdateGoldenFiles
        ? ETheme.loadAssetsForWidgetTests
        : ETheme.loadFontsForWidgetTests,
  );
  // Nothing is copied: the Runner that reads the clipboard is not in a test.
  setUp(
    () => TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('workbench/picture_clipboard'),
          (call) async => null,
        ),
  );

  final DateTime now = screenshotMoment;
  DateTime ago(Duration duration) => now.subtract(duration);

  final waitingLongest = ReceivedFeedback(
    id: 'waiting-longest',
    app: 'workouts',
    message:
        'The rest timer covers the last set when the list is long, so I have '
        'to scroll to log it. Move it under the list or let me drag it away.',
    sentAt: ago(const Duration(days: 2, hours: 3)),
    platform: 'iOS 430x932',
    status: FeedbackStatus.waiting,
    hasScreenshot: true,
    hasMarkedScreenshot: true,
    marks: const [
      PictureMark(
        note: 'The timer covers this row',
        lineStart: Point(380, 300),
      ),
      PictureMark(note: '', lineStart: Point(380, 600)),
    ],
  );
  final waitingScreenshotOnly = ReceivedFeedback(
    id: 'waiting-screenshot-only',
    app: 'books',
    message: '',
    sentAt: ago(const Duration(hours: 5)),
    platform: 'iOS 430x932',
    status: FeedbackStatus.waiting,
    hasScreenshot: true,
  );
  final started = ReceivedFeedback(
    id: 'started',
    app: 'workouts',
    message: 'Show the warmup weight in the summary',
    summary: 'The workout summary should list the warmup weight too.',
    sentAt: ago(const Duration(hours: 7)),
    platform: 'macOS 1440x900',
    status: FeedbackStatus.working,
    hasScreenshot: false,
    startedAt: ago(const Duration(minutes: 12)),
    progress: FeedbackProgress(
      step: 'Running workbench tests',
      updatedAt: ago(const Duration(seconds: 20)),
      plan: [
        PlanStep(
          title: 'Find where the summary is built',
          doneAt: ago(const Duration(minutes: 9)),
        ),
        PlanStep(
          title: 'List the warmup weight',
          doneAt: ago(const Duration(minutes: 5)),
        ),
        const PlanStep(title: 'Check the layout on both screens'),
        const PlanStep(title: 'Install it on your iPhone and Mac'),
      ],
      diary: [
        SessionSentence(
          at: ago(const Duration(minutes: 11)),
          text: "I'm reading how the summary adds up each exercise.",
        ),
        SessionSentence(
          at: ago(const Duration(minutes: 1)),
          text: 'The summary now lists the warmup weight. Checking the layout.',
        ),
      ],
      spans: [
        for (final (activity, minutesAgo) in [
          (SessionActivity.reading, 11),
          (SessionActivity.running, 10),
          (SessionActivity.reading, 9),
          (SessionActivity.changing, 7),
          (SessionActivity.reading, 5),
          (SessionActivity.changing, 4),
          (SessionActivity.running, 2),
        ])
          ActivitySpan(
            activity: activity,
            startedAt: ago(Duration(minutes: minutesAgo)),
          ),
      ],
    ),
  );
  final resolvedThisWeek = ReceivedFeedback(
    id: 'resolved-this-week',
    app: 'finances',
    message: 'Totals row should stay visible while scrolling',
    sentAt: ago(const Duration(days: 4)),
    platform: 'macOS 1440x900',
    status: FeedbackStatus.resolved,
    hasScreenshot: false,
    startedAt: ago(const Duration(days: 3)),
    resolvedAt: ago(const Duration(days: 3)),
    resolution:
        'Pinned the totals row to the bottom of the table, so it stays in view '
        'while the accounts above it scroll.',
    changeSummary: 'The totals row now stays in view.',
  );
  final resolvedLastMonth = ReceivedFeedback(
    id: 'resolved-last-month',
    app: 'health',
    message: 'Dates are cut off',
    sentAt: ago(const Duration(days: 31)),
    platform: 'iOS 430x932',
    status: FeedbackStatus.resolved,
    hasScreenshot: false,
    resolvedAt: ago(const Duration(days: 30)),
    resolution: 'Shortened the dates.',
    changeSummary: 'Dates fit again.',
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
    VoidCallback? onReopenSelected,

    /// Sends follow-ups, as the app around the screen does.
    bool canFollowUp = false,

    /// Items the Mac is running tests for.
    List<String> testingIds = const [],
    List<HeldCheckout> heldCheckouts = const [],
    Future<void> Function(HeldCheckout checkout)? handOverCheckout,
  }) async {
    screen.apply(tester);
    final SampleCheckouts checkouts = (await tester.runAsync(
      SampleCheckouts.create,
    ))!;
    addTearDown(checkouts.delete);
    final openCounts = <int>[];
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        theme: ETheme.material3Dark,
        debugShowCheckedModeBanner: false,
        navigatorKey: navigatorKey,
        builder: canFollowUp
            ? (context, routes) => SendFeedbackAnywhere(
                appName: 'Workbench',
                outbox: _InstantOutbox(service),
                navigatorKey: navigatorKey,
                routes: routes!,
              )
            : null,
        home: FeedbackScreen(
          feed: ReceivedFeedbackFeed(service),
          trigger: sampleDeployTrigger(
            checkouts.projects,
            heldCheckouts: heldCheckouts,
            handOverCheckout: handOverCheckout,
            factoryReport: FactoryReport(
              memoryTotalGB: 16,
              swapTotalGB: 2,
              diskTotalGB: 460,
              vitalsHistory: [
                MachineReading(
                  at: DateTime(2026),
                  load: 1,
                  memoryUsedGB: 8,
                  swapUsedGB: 0,
                  freeDiskGB: 100,
                ),
              ],
              isPaused: false,
              holdReason: null,
              warnings: const [],
              load: 1,
              coreCount: 8,
              freeDiskGB: 100,
              gpuPercent: 0,
              gpuApps: const [],
              owners: const [],
              bootedSimulators: const [],
              testRuns: [
                if (testingIds.isNotEmpty)
                  TestRun(feedbackIds: testingIds, isWaiting: false),
              ],
            ),
          ),
          onReopenSelected: onReopenSelected,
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

  /// Written with `--update-goldens` and never compared. Drawing it again at
  /// another time gives the same pixels.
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
  ].drawnThisRun) {
    final bool isPhone = !name.startsWith('mac');

    testWidgetsAtScreenshotMoment(
      'what holds the train needs you, and is handed over ($name)',
      (tester) async {
        final held = HeldCheckout(
          repo: 'Flutter/workbench',
          waitingItemCount: 5,
          waitingSince: ago(const Duration(minutes: 64)),
          files: const [
            HeldFile(
              file: 'lib/finishing/shipped_change_finisher.dart',
              writer: 'Why the train is stuck',
              isBeingWritten: true,
              blocksTrain: true,
            ),
            HeldFile(
              file: 'lib/release_train/release_train_runner.dart',
              writer: null,
              isBeingWritten: false,
              blocksTrain: true,
            ),
            HeldFile(
              file: 'test/shipped_change_finisher_test.dart',
              writer: 'Why the train is stuck',
              isBeingWritten: true,
              blocksTrain: false,
            ),
          ],
        );
        final handedOver = <HeldCheckout>[];
        final List<int> openCounts = await openFeedback(
          tester,
          screen: screen,
          service: sampleFeedbackService(received: received),
          heldCheckouts: [held],
          handOverCheckout: (checkout) async => handedOver.add(checkout),
        );

        expect(openCounts.last, 4);
        expect(find.textContaining('5 items wait'), findsWidgets);
        if (isPhone) {
          await updateScreenshot(tester, 'held-train-list-iphone');
          await tester.tap(find.textContaining('5 items wait'));
          await tester.pumpAndSettle();
          await tester.loadImages();
        }
        expect(find.text('Unknown writer'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await updateScreenshot(tester, 'held-train-$name');

        // A session is mid-edit, so it asks first.
        await tester.tap(find.text('Hand over to the train'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Wait'));
        await tester.pumpAndSettle();
        expect(handedOver, isEmpty);

        await tester.tap(find.text('Hand over to the train'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Hand over anyway'));
        await tester.pumpAndSettle();
        expect(handedOver.single.files, held.files);
      },
    );

    testWidgetsAtScreenshotMoment(
      'one tap answers, then the next question shows ($name)',
      (tester) async {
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
        expect(find.text('Needs you 2'), findsOneWidget);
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
        expect(
          find.text('Type your answer…', findRichText: true),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgetsAtScreenshotMoment(
      'a permission prompt is shown whole, to turn down ($name)',
      (tester) async {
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
      },
    );

    testWidgetsAtScreenshotMoment(
      'a feedback session\'s question shows its pictures ($name)',
      (tester) async {
        final posted = <String>[];
        final aboutFeedback = ReceivedFeedback(
          id: '0a1b2c3d-waiting',
          app: 'workouts',
          message: 'The rest timer covers the last set.',
          sentAt: ago(const Duration(hours: 2)),
          platform: 'iOS 430x932',
          status: FeedbackStatus.working,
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
        expect(find.textContaining(_stageHeading), findsNothing);
        if (isPhone) {
          await tester.tap(find.textContaining('3 pictures'));
          await tester.pumpAndSettle();
        }
        await tester.pump(const Duration(milliseconds: 50));
        await tester.loadImages();
        expect(find.text('Your screenshot'), findsOneWidget);
        expect(find.byType(Image), findsAtLeast(3));
        expect(tester.takeException(), isNull);
        await updateScreenshot(tester, 'feedback-pictures-$name');

        await tester.tap(find.widgetWithText(TextButton, 'Choose').last);
        await tester.pump(const Duration(milliseconds: 50));
        expect(posted.single, contains('"Floating"'));
      },
    );
  }

  testWidgetsAtScreenshotMoment(
    'a shipment the factory cannot finish needs you, and says why',
    (tester) async {
      final stuck = ReceivedFeedback(
        id: 'stuck',
        app: 'books',
        message: 'Sort the shelf by when I last read each book',
        summary: 'The shelf should sort by when each book was last read.',
        sentAt: ago(const Duration(hours: 2)),
        platform: 'iOS 430x932',
        status: FeedbackStatus.working,
        hasScreenshot: false,
        shippedAt: ago(const Duration(minutes: 40)),
        stuckShipment: StuckShipment(
          since: ago(const Duration(minutes: 25)),
          reason: 'Workbench daemon is not running.',
        ),
      );
      await openFeedback(
        tester,
        screen: EScreenFixture.ethansIphone,
        service: sampleFeedbackService(received: [stuck]),
      );
      expect(find.text('Needs you 1'), findsOneWidget);
      expect(find.text('Factory stuck'), findsOneWidget);
      await updateScreenshot(tester, 'stuck-shipment-list');

      await tester.tap(find.text(stuck.summary!));
      await tester.pumpAndSettle();
      expect(find.text('The factory cannot finish this'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await updateScreenshot(tester, 'stuck-shipment-detail');
    },
  );

  testWidgetsAtScreenshotMoment(
    'an opened item says what its session is doing, and keeps up',
    (tester) async {
      final shown = [started];
      await openFeedback(
        tester,
        screen: EScreenFixture.ethansIphone,
        service: sampleFeedbackService(received: shown),
      );
      expect(find.text('Check the layout on both screens'), findsOneWidget);

      // The list names it by the session's summary, not by the message.
      expect(find.text(started.message), findsNothing);
      await tester.tap(find.text(started.summary!));
      await tester.pumpAndSettle();
      expect(find.text("Claude's plan  ·  2 of 4 done"), findsOneWidget);
      // What the panels say can be selected and copied.
      expect(
        SelectionContainer.maybeOf(
          tester.element(find.text('Check the layout on both screens')),
        ),
        isNotNull,
      );
      expect(find.text('Reading'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await updateScreenshot(tester, 'progress-iphone');

      shown[0] = ReceivedFeedback(
        id: started.id,
        app: started.app,
        message: started.message,
        sentAt: started.sentAt,
        platform: started.platform,
        status: FeedbackStatus.working,
        hasScreenshot: false,
        startedAt: started.startedAt,
        progress: FeedbackProgress(
          step: 'Deploying workbench',
          updatedAt: screenshotMoment,
        ),
      );
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(find.text('Deploying workbench'), findsOneWidget);
    },
  );

  final designFirstRequest = ReceivedFeedback(
    id: '0a1b2c3d-design-first',
    app: 'workouts',
    message:
        'Let me plan a week at a time, so I stop guessing what to train next.',
    sentAt: ago(const Duration(hours: 2)),
    platform: 'Workbench',
    status: FeedbackStatus.review,
    hasScreenshot: false,
    startedAt: ago(const Duration(hours: 1)),
    designFirstStep: DesignFirstStep.pick,
  );
  const designs = {
    'Week strip': 'Seven days in a row, swiped as one. Hides the details.',
    'Balance first':
        'Shows what the week lacks, then fills it. Slower to edit.',
    'Written plan': 'You type the week in words. No overview while typing.',
    'Card deck': 'Deal a session onto each day. Needs two hands.',
    'Rolling next': 'Only ever the next three sessions. No fixed week.',
  };
  final designReview = <String, Object?>{
    'sessionId': designFirstRequest.id,
    'id': 'review-1',
    'title': 'Feedback 0a1b2c3d',
    'askedAt': ago(const Duration(minutes: 4)).toUtc().toIso8601String(),
    'context':
        'Training should feel decided for you. A week you can see at once '
        'removes the daily question of what to do.',
    'questions': [
      {
        'question': 'Which design should be built?',
        'header': 'Design',
        'multiSelect': false,
        'stepsHeldUp': 3,
        'options': [
          for (final MapEntry(key: name, value: idea) in designs.entries)
            {'label': name, 'description': idea},
        ],
      },
    ],
    'pictures': [
      for (final name in designs.keys)
        {'label': name, 'prompt': 0, 'option': name},
    ],
  };

  for (final (name, screen) in [
    ('iphone', EScreenFixture.ethansIphone),
    ('mac', EScreenFixture.macWindow(width: 1440, height: 1500)),
  ].drawnThisRun) {
    testWidgetsAtScreenshotMoment(
      'five designs are offered, each with its idea ($name)',
      (tester) async {
        final posted = <String>[];
        await openFeedback(
          tester,
          screen: screen,
          service: sampleFeedbackService(
            received: [designFirstRequest],
            questions: [designReview],
            onAnswerPosted: (answer) => posted.add(answer.body),
          ),
        );
        if (name == 'iphone') {
          await tester.tap(
            find.textContaining('Which design should be built?'),
          );
          await tester.pumpAndSettle();
        }
        await tester.pump(const Duration(milliseconds: 50));
        await tester.loadImages();
        for (final (index, MapEntry(key: design, value: idea))
            in designs.entries.indexed) {
          expect(find.text('${index + 1} · $design'), findsOneWidget);
          expect(find.text(idea), findsOneWidget);
        }
        expect(find.widgetWithText(TextButton, 'Choose'), findsNWidgets(5));
        expect(tester.takeException(), isNull);
        await updateScreenshot(tester, 'design-pick-$name');

        final Finder second = find.widgetWithText(TextButton, 'Choose').at(1);
        await tester.ensureVisible(second);
        await tester.tap(second);
        await tester.pump(const Duration(milliseconds: 50));
        expect(posted.single, contains('"Balance first"'));
        await tester.pumpAndSettle();
      },
    );
  }

  testWidgetsAtScreenshotMoment(
    'a build that departs from the design asks about it beside the design',
    (tester) async {
      final posted = <String>[];
      await openFeedback(
        tester,
        screen: EScreenFixture.macWindow(width: 1440, height: 1100),
        service: sampleFeedbackService(
          received: [designFirstRequest],
          questions: [
            {
              ...designReview,
              'context':
                  'Built the balance view. Seven full-width bars do not fit '
                  'on the iPhone.',
              'questions': [
                {
                  'question': 'Ship it with thinner bars?',
                  'header': 'Review',
                  'options': [
                    {
                      'label': 'Ship it',
                      'description':
                          'Ship it as described. To have something else '
                          'done, write it below.',
                    },
                  ],
                },
              ],
              'pictures': [
                {'label': 'The design you picked', 'prompt': 0},
                {'label': 'iPhone', 'prompt': 0},
              ],
            },
          ],
          onAnswerPosted: (answer) => posted.add(answer.body),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.loadImages();
      expect(find.text('The design you picked'), findsOneWidget);
      expect(find.text('Say what to change first'), findsOneWidget);
      await updateScreenshot(tester, 'design-review-mac');
      await tester.tap(find.text('Ship it'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(posted.single, contains('"Ship it"'));
      await tester.pumpAndSettle();
    },
  );

  testWidgetsAtScreenshotMoment('design-first work shows its own steps', (
    tester,
  ) async {
    await openFeedback(
      tester,
      screen: EScreenFixture.ethansIphone,
      service: sampleFeedbackService(
        received: [
          ReceivedFeedback(
            id: designFirstRequest.id,
            app: designFirstRequest.app,
            message: designFirstRequest.message,
            sentAt: designFirstRequest.sentAt,
            platform: designFirstRequest.platform,
            status: FeedbackStatus.waiting,
            hasScreenshot: false,
            startedAt: designFirstRequest.startedAt,
            designFirstStep: DesignFirstStep.build,
            progress: FeedbackProgress(
              step: 'Running workouts tests',
              updatedAt: now,
            ),
          ),
        ],
      ),
    );
    expect(find.text('Build · Running workouts tests'), findsOneWidget);
    await tester.tap(find.text(designFirstRequest.message));
    await tester.pumpAndSettle();
    for (final step in ['Design', 'Pick', 'Build', 'Review', 'Ship']) {
      expect(find.text(step), findsOneWidget);
    }
    expect(find.text('If needed'), findsOneWidget);
    expectNothingElseCutOff(tester);
    await updateScreenshot(tester, 'design-steps-iphone');
  });

  /// The plan-a-week request while its picked design is being built.
  ReceivedFeedback buildingThePick({
    DateTime? stopRequestedAt,
    DateTime? stoppedByUserAt,
  }) => ReceivedFeedback(
    id: designFirstRequest.id,
    app: designFirstRequest.app,
    message: designFirstRequest.message,
    sentAt: designFirstRequest.sentAt,
    platform: designFirstRequest.platform,
    status: stoppedByUserAt == null
        ? FeedbackStatus.working
        : FeedbackStatus.stopped,
    hasScreenshot: false,
    startedAt: designFirstRequest.startedAt,
    designFirstStep: DesignFirstStep.build,
    canStop: stopRequestedAt == null && stoppedByUserAt == null,
    stopRequestedAt: stopRequestedAt,
    stoppedByUserAt: stoppedByUserAt,
    progress: FeedbackProgress(
      step: 'Running workouts tests',
      updatedAt: now,
      plan: [
        PlanStep(
          title: 'Draw the week',
          doneAt: ago(const Duration(minutes: 9)),
        ),
        const PlanStep(title: 'Run the tests'),
        const PlanStep(title: 'Ship it'),
      ],
      diary: [
        SessionSentence(
          at: ago(const Duration(minutes: 9)),
          text: 'The bars are in; the seven days sit under them.',
        ),
      ],
    ),
    reviews: [
      FeedbackReview(
        id: 'drawn',
        kind: FeedbackReviewKind.design,
        askedAt: ago(const Duration(hours: 1)),
        prose: 'Training should feel decided for you.',
        designs: [
          for (final MapEntry(key: name, value: idea) in designs.entries)
            ReviewedDesign(name: name, idea: idea),
        ],
        pictures: [
          for (final name in designs.keys)
            ReviewPicture(label: name, file: name, design: name),
        ],
        answer: 'Balance first',
        answeredAt: ago(const Duration(minutes: 50)),
      ),
    ],
  );

  for (final (name, screen) in [
    ('iphone', EScreenFixture.ethansIphone),
    ('mac', EScreenFixture.macWindow(width: 1440, height: 900)),
  ].drawnThisRun) {
    testWidgetsAtScreenshotMoment(
      'each step opens what was shown at it ($name)',
      (tester) async {
        await openFeedback(
          tester,
          screen: screen,
          service: sampleFeedbackService(received: [buildingThePick()]),
        );
        if (name == 'iphone') {
          await tester.tap(find.text(designFirstRequest.message));
          await tester.pumpAndSettle();
        }
        await tester.pump(const Duration(milliseconds: 50));
        await tester.loadImages();
        // The build has nothing to show yet, so the pick is what is open.
        expect(find.text('What you were shown at Pick'), findsOneWidget);
        expect(find.text('✓ 2 · Balance first'), findsOneWidget);
        expect(find.text('5 · Rolling next'), findsOneWidget);
        expect(
          find.textContaining('You  Balance first', findRichText: true),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await updateScreenshot(tester, 'design-history-$name');

        await tester.tap(find.text('Design'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.loadImages();
        expect(find.text('What you were shown at Design'), findsOneWidget);
        expect(find.text('✓ 2 · Balance first'), findsNothing);
        for (final idea in designs.values) {
          expect(find.text(idea), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgetsAtScreenshotMoment('the build can be stopped from its steps', (
    tester,
  ) async {
    final stopped = <String>[];
    await openFeedback(
      tester,
      screen: EScreenFixture.macWindow(width: 1440, height: 900),
      service: sampleFeedbackService(
        received: [buildingThePick()],
        onStopPosted: (stop) => stopped.add(stop.url.path),
      ),
    );
    await tester.tap(find.text('Stop the build'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(stopped.single, '/feedback/${designFirstRequest.id}/stop');
    expect(find.text('Stopping'), findsOneWidget);
  });

  for (final (name, screen) in [
    ('iphone', EScreenFixture.ethansIphone),
    ('mac', EScreenFixture.macWindow(width: 1100, height: 900)),
  ].drawnThisRun) {
    testWidgetsAtScreenshotMoment('a long message folds, under a way into its '
        'session ($name)', (tester) async {
      final (TargetPlatform platform, String sessionLink) = name == 'iphone'
          ? (TargetPlatform.iOS, 'https://claude.ai/code/session_01abc')
          : (TargetPlatform.macOS, 'claude://claude.ai/epitaxy/session_01abc');
      debugDefaultTargetPlatformOverride = platform;
      final String message = List.filled(
        40,
        'The sync failed with a long error.',
      ).join(' ');
      await openFeedback(
        tester,
        screen: screen,
        service: sampleFeedbackService(
          received: [
            ReceivedFeedback(
              id: 'long-message',
              app: 'workouts',
              message: message,
              sentAt: now,
              platform: 'ios',
              status: FeedbackStatus.resolved,
              hasScreenshot: false,
              resolvedAt: now,
              resolution: 'Fixed the sync.',
              changeSummary: 'Fixed the sync.',
              claudeAppSession: const ClaudeAppSession(
                remoteControlId: 'session_01abc',
              ),
            ),
          ],
        ),
      );
      await tester.tap(find.text('Fixed the sync.').first);
      await tester.pumpAndSettle();
      await tester.loadImages();
      expect(
        tester
            .widget<OpenSessionButton>(find.byType(OpenSessionButton))
            .sessionLink
            .toString(),
        sessionLink,
      );
      final double foldedHeight = tester
          .getSize(find.text(message).last)
          .height;
      await tester.tap(find.text('Show all'));
      await tester.pump();
      expect(
        tester.getSize(find.text(message).last).height,
        greaterThan(foldedHeight),
      );
      expect(find.text('Show less'), findsOneWidget);
      expect(tester.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgetsAtScreenshotMoment(
    'a resolved item opens a step only when pressed',
    (tester) async {
      final ReceivedFeedback built = buildingThePick();
      await openFeedback(
        tester,
        screen: EScreenFixture.ethansIphone,
        service: sampleFeedbackService(
          received: [
            ReceivedFeedback(
              id: built.id,
              app: built.app,
              message: built.message,
              sentAt: built.sentAt,
              platform: built.platform,
              status: FeedbackStatus.resolved,
              hasScreenshot: false,
              resolvedAt: now,
              resolution: 'Shipped the balance view.',
              changeSummary: 'Shipped the balance view.',
              designFirstStep: DesignFirstStep.ship,
              reviews: built.reviews,
              shippedScreens: const [
                ReviewPicture(label: 'iPhone', file: 'Built'),
              ],
            ),
          ],
        ),
      );
      await tester.tap(find.text('Shipped the balance view.'));
      await tester.pumpAndSettle();
      expect(find.text('Shipped the balance view.'), findsOneWidget);
      expect(find.text('5 · Rolling next'), findsNothing);

      await tester.tap(find.text('Pick'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.loadImages();
      expect(find.text('✓ 2 · Balance first'), findsOneWidget);
      expect(find.text('Not needed'), findsOneWidget);

      await tester.tap(find.text('Build'));
      await tester.pumpAndSettle();
      await tester.loadImages();
      expect(find.text('What you were shown at Build'), findsOneWidget);
      expect(find.text('iPhone'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await updateScreenshot(tester, 'design-shipped-iphone');
    },
  );

  for (final (name, screen) in [
    ('iphone', EScreenFixture.ethansIphone),
    ('mac', EScreenFixture.macWindow(width: 1100, height: 1500)),
  ].drawnThisRun) {
    testWidgetsAtScreenshotMoment('a resolved item says how it went above the '
        'conversation ($name)', (tester) async {
      PastSession past(
        Duration began,
        List<String> steps,
        String said, {
        required TokenCounts? tokens,
      }) {
        final DateTime startedAt = resolvedThisWeek.sentAt.add(began);
        DateTime after(int minutes) =>
            startedAt.add(Duration(minutes: minutes));
        return PastSession(
          startedAt: startedAt,
          progress: FeedbackProgress(
            step: 'Done',
            updatedAt: after(12),
            plan: [
              for (final (index, step) in steps.indexed)
                PlanStep(
                  title: step,
                  doneAt: index < steps.length - 1
                      ? after(4 * index + 4)
                      : null,
                ),
            ],
            diary: [SessionSentence(at: after(11), text: said)],
            spans: [
              ActivitySpan(
                activity: SessionActivity.reading,
                startedAt: startedAt,
              ),
              ActivitySpan(
                activity: SessionActivity.changing,
                startedAt: after(5),
              ),
              ActivitySpan(
                activity: SessionActivity.running,
                startedAt: after(9),
              ),
            ],
            tokens: tokens,
            landedAt: after(11),
          ),
        );
      }

      await openFeedback(
        tester,
        screen: screen,
        service: sampleFeedbackService(
          received: [resolvedThisWeek],
          workRecords: {
            resolvedThisWeek.id: [
              past(
                const Duration(minutes: 3),
                [
                  'Find where time is cut',
                  'Draw the sheet',
                  'Ask which design',
                ],
                'Three ways to cut are ready for you.',
                tokens: null,
              ),
              past(
                const Duration(minutes: 30),
                ['Build the sheet', 'Test it', 'Ship it'],
                'The sheet is built and tested.',
                tokens: const TokenCounts(
                  newInput: 90400,
                  reread: 1108000,
                  written: 12300,
                ),
              ),
            ],
          },
        ),
      );
      await tester.tap(
        find.text(
          resolvedThisWeek.changeSummary ??
              resolvedThisWeek.summary ??
              resolvedThisWeek.message,
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.loadImages();

      // Both sessions in one card: work, tokens and what was said last,
      // with no plan of a session that is over.
      expect(find.text('24 min of work'), findsOneWidget);
      expect(find.text('1.21M tokens in 1 of 2 sessions'), findsOneWidget);
      expect(find.textContaining("Claude's plan"), findsNothing);
      expect(
        find.textContaining('The sheet is built and tested.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Three ways to cut are ready for you.'),
        findsNothing,
      );
      expect(
        tester.getTopLeft(find.text('How it went')).dy,
        greaterThan(tester.getTopLeft(find.text('Result')).dy),
      );
      expect(
        tester.getTopLeft(find.byType(FeedbackConversationPanel)).dy,
        greaterThan(tester.getTopLeft(find.text('How it went')).dy),
      );
      expect(tester.takeException(), isNull);
      await updateScreenshot(tester, 'feedback-how-it-went-$name');

      // A stretch says how long it was and what had been said by then. The
      // first is the wait for a session.
      await tester.ensureVisible(find.byType(TimeStrip));
      await tester.pumpAndSettle();
      await tester.tapAt(
        tester.getBottomLeft(find.byType(TimeStrip)) + const Offset(2, -4),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('· Waiting for a session ·'), findsOneWidget);
    });
  }

  for (final (name, screen) in [
    ('iphone14promax', EScreenFixture.ethansIphone),
    ('mac', EScreenFixture.macWindow(width: 1440, height: 1700)),
  ].drawnThisRun) {
    testWidgetsAtScreenshotMoment(
      'the strip says when each message was picked up ($name)',
      (tester) async {
        final DateTime began = ago(const Duration(minutes: 45));
        DateTime after(int minutes) => began.add(Duration(minutes: minutes));
        FeedbackProgress session(
          List<(int, SessionActivity)> spans,
          List<(int, String)> said, {
          Map<int, String> summaries = const {},
          required int until,
        }) => FeedbackProgress(
          step: 'Set the countdown in the Watch digits',
          updatedAt: after(until),
          spans: [
            for (final (minute, activity) in spans)
              ActivitySpan(activity: activity, startedAt: after(minute)),
          ],
          diary: [
            for (final (minute, text) in said)
              SessionSentence(
                at: after(minute),
                text: text,
                summary: summaries[minute],
              ),
          ],
        );
        FeedbackMessage message(
          String id,
          int sent,
          String text, {
          int? pickedUp,
        }) => FeedbackMessage(
          id: id,
          author: FeedbackAuthor.user,
          text: text,
          at: after(sent),
          pickedUpAt: pickedUp == null ? null : after(pickedUp),
          isAwaitingPickUp: pickedUp == null,
          isUnread: pickedUp == null,
        );
        final history = ReceivedFeedback(
          id: 'diary',
          app: 'workouts',
          message: 'The rest timer should stay in view while you log a set.',
          sentAt: after(-1),
          platform: 'iOS 430x932',
          status: FeedbackStatus.working,
          hasScreenshot: false,
          startedAt: began,
          designFirstStep: DesignFirstStep.build,
          reviews: [
            FeedbackReview(
              id: 'designs',
              kind: FeedbackReviewKind.design,
              askedAt: after(6),
              answeredAt: after(12),
              answer: 'Combine designs 3 and 4',
              prose: 'The timer has to stay in view.',
              designs: [
                for (final design in ['One', 'Two', 'Three', 'Four', 'Five'])
                  ReviewedDesign(name: design, idea: 'An idea.'),
              ],
              pictures: [
                for (final design in ['One', 'Two', 'Three', 'Four', 'Five'])
                  ReviewPicture(label: design, file: design, design: design),
              ],
            ),
          ],
          conversation: [
            message('first', 12, 'Combine designs 3 and 4', pickedUp: 13),
            message(
              'second',
              17,
              "Also show the last set's weight under the timer",
              pickedUp: 27,
            ),
            message(
              'third',
              33,
              'Use the bigger digits from the Watch',
              pickedUp: 36,
            ),
            message('fourth', 42, 'Skip the animation, it is not worth it'),
          ],
          progress: session(
            [
              (13, SessionActivity.reading),
              (15, SessionActivity.changing),
              (27, SessionActivity.running),
              (30, SessionActivity.waiting),
              (36, SessionActivity.reading),
              (38, SessionActivity.changing),
              (40, SessionActivity.testing),
              (43, SessionActivity.running),
            ],
            [
              (16, 'Building 3 + 4: the timer docks above the set list.'),
              (20, 'The dock keeps its height while the list scrolls.'),
              (28, "Adding the last set's weight under the countdown."),
              (37, 'Using the Watch digit style, at a fixed width.'),
              (39, 'Reading the timer widget.'),
            ],
            summaries: {16: 'Docking the timer above the set list.', 39: ''},
            until: 45,
          ),
        );

        await openFeedback(
          tester,
          screen: screen,
          service: sampleFeedbackService(
            received: [history],
            workRecords: {
              history.id: [
                PastSession(
                  startedAt: began,
                  progress: session(
                    [
                      (0, SessionActivity.reading),
                      (2, SessionActivity.changing),
                      (5, SessionActivity.running),
                    ],
                    [(3, 'The timer is rebuilt on every tick.')],
                    until: 6,
                  ),
                ),
              ],
            },
          ),
        );
        await tester.tap(find.text(history.message).first);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.loadImages();
        await tester.ensureVisible(find.byType(TimeStrip));
        await tester.pumpAndSettle();

        String toTheSecond(int minute) =>
            after(minute).clockTime(withSeconds: true);
        expect(find.text('4 is still waiting'), findsOneWidget);
        // Waits on the review and on the dialog are told as one.
        expect(find.text('12 min waiting for you'), findsOneWidget);
        final detail = find.byKey(const ValueKey('how it went detail'));
        Finder inDetail(String text) =>
            find.descendant(of: detail, matching: find.textContaining(text));
        // What was said last, and nothing that holds nothing for the owner.
        expect(inDetail('Using the Watch digit style'), findsOneWidget);
        expect(find.textContaining('Reading the timer widget'), findsNothing);

        for (final (number, sent, pickUp) in [
          (1, 12, 'picked up ${toTheSecond(13)}'),
          (2, 17, 'picked up ${toTheSecond(27)}'),
          (4, 42, 'still waiting'),
        ]) {
          await tester.tap(find.byKey(ValueKey(('pin', number))));
          await tester.pumpAndSettle();
          expect(
            inDetail('Message $number · sent ${toTheSecond(sent)} · $pickUp'),
            findsOneWidget,
          );
        }
        // Pins sent close together do not cover each other.
        final List<Rect> pins = [
          for (final number in [1, 2, 3, 4])
            tester.getRect(find.byKey(ValueKey(('pin', number)))),
        ];
        for (final (index, pin) in pins.indexed) {
          for (final other in pins.skip(index + 1)) {
            expect(pin.overlaps(other), isFalse, reason: '$pin over $other');
          }
        }
        expect(tester.takeException(), isNull);
        await updateScreenshot(tester, 'feedback-how-it-went-messages-$name');
      },
    );
  }

  testWidgetsAtScreenshotMoment(
    'feedback its session has not read is taken back, not stopped',
    (tester) async {
      final stopped = <String>[];
      ReceivedFeedback item({DateTime? takenBackAt}) => ReceivedFeedback(
        id: 'given',
        app: 'workbench',
        message: 'Redesign the agents tab.',
        sentAt: ago(const Duration(minutes: 8)),
        platform: 'iOS 430x932',
        status: takenBackAt == null
            ? FeedbackStatus.working
            : FeedbackStatus.stopped,
        hasScreenshot: false,
        canStop: takenBackAt == null,
        takenBackAt: takenBackAt,
        sharedSession: takenBackAt == null
            ? const SharedFeedbackSession(feedbackId: 'other', isUnread: true)
            : null,
        progress: takenBackAt == null
            ? FeedbackProgress(
                step: 'Given to a session already at work, which reads it next',
                updatedAt: ago(const Duration(minutes: 5)),
              )
            : null,
      );
      Future<void> open(ReceivedFeedback feedback) async {
        await openFeedback(
          tester,
          screen: EScreenFixture.ethansIphone,
          canFollowUp: true,
          service: sampleFeedbackService(
            received: [feedback],
            onStopPosted: (stop) => stopped.add(stop.url.path),
          ),
        );
        await tester.tap(find.text(feedback.message).first);
        await tester.pumpAndSettle();
      }

      await open(item());
      expect(find.text('Stop'), findsNothing);
      await tester.tap(find.text('Take back'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(stopped.single, '/feedback/given/stop');
      expect(find.text('Taking back'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      await open(item(takenBackAt: now));
      expect(find.text('You took it back'), findsOneWidget);
      expect(find.text('Start'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final (size, screen) in [
    ('phone', EScreenFixture.ethansIphone),
    ('mac', EScreenFixture.macWindow(width: 1440, height: 900)),
  ]) {
    testWidgetsAtScreenshotMoment(
      'an answered item says that it waits for a bay ($size)',
      (tester) async {
        ReceivedFeedback item(
          String id,
          String app,
          String message, {
          FeedbackStatus status = FeedbackStatus.waiting,
          AnswerWait? answerWait,
          int? queuePosition,
        }) => ReceivedFeedback(
          id: '$id-0000-0000-0000-000000000000',
          app: app,
          message: message,
          sentAt: ago(const Duration(hours: 1)),
          platform: 'iOS 430x932',
          status: status,
          hasScreenshot: false,
          canStop: answerWait != null,
          answerWait: answerWait,
          queuePosition: queuePosition,
        );
        await openFeedback(
          tester,
          screen: screen,
          service: sampleFeedbackService(
            received: [
              item(
                'held0001',
                'books',
                'Group the shelf by series',
                answerWait: AnswerWait.bay,
                queuePosition: 0,
              ),
              item(
                'wait0001',
                'health',
                'Filter notes by tag',
                queuePosition: 1,
              ),
            ],
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('Needs you 0'), findsNothing);
        expect(find.text(AnswerWait.bay.chipLabel), findsWidgets);
        expect(find.text(AnswerWait.bay.caption), findsWidgets);
        // Its session would go on, unaware.
        expect(find.text('Block on another'), findsNothing);
        final String? renderDir = Platform.environment['RENDER_DIR'];
        if (renderDir == null || !autoUpdateGoldenFiles) return;
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('$renderDir/feedback_answered_$size.png'),
        );
      },
    );
  }

  testWidgetsAtScreenshotMoment('a session the user stopped says so', (
    tester,
  ) async {
    await openFeedback(
      tester,
      screen: EScreenFixture.macWindow(width: 1440, height: 900),
      service: sampleFeedbackService(
        received: [buildingThePick(stoppedByUserAt: now)],
      ),
    );
    expect(find.text('You stopped it'), findsNWidgets(2));
    expect(find.text('Stop the build'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final (name, screen) in [
    ('iphone', EScreenFixture.ethansIphone),
    ('mac', EScreenFixture.macWindow(width: 1440, height: 900)),
  ].drawnThisRun) {
    testWidgetsAtScreenshotMoment(
      'stopped feedback resumes with one button ($name)',
      (tester) async {
        final followUps = <Map<String, dynamic>>[];
        await openFeedback(
          tester,
          screen: screen,
          canFollowUp: true,
          service: sampleFeedbackService(
            received: [buildingThePick(stoppedByUserAt: now)],
            onFollowUpSent: (request) {
              followUps.add(jsonDecode(request.body) as Map<String, dynamic>);
            },
          ),
        );
        if (name == 'iphone') {
          await tester.tap(find.text(designFirstRequest.message));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text('Resume'));
        await tester.pumpUntil(
          () => followUps.isNotEmpty,
          what: 'the follow-up is sent',
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(followUps.single['text'], 'Resume.');
        expect(find.text('Resuming'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final (name, screen) in [
    ('iphone', EScreenFixture.ethansIphone),
    ('mac', EScreenFixture.macWindow(width: 1440, height: 900)),
  ].drawnThisRun) {
    testWidgetsAtScreenshotMoment('blocked feedback links to what blocks it '
        '($name)', (tester) async {
      final blocker = ReceivedFeedback(
        id: 'bigger-text',
        app: 'workbench',
        message: 'The text on this screen is bigger than everywhere else.',
        sentAt: ago(const Duration(minutes: 40)),
        platform: 'iOS 430x932',
        status: FeedbackStatus.review,
        hasScreenshot: false,
        startedAt: ago(const Duration(minutes: 30)),
        designFirstStep: DesignFirstStep.review,
      );
      final blocked = ReceivedFeedback(
        id: 'offline-message',
        app: 'workbench',
        message: 'Say the MacBook went offline, not a client exception.',
        sentAt: ago(const Duration(minutes: 35)),
        platform: 'Workbench',
        status: FeedbackStatus.blocked,
        hasScreenshot: false,
        startedAt: ago(const Duration(minutes: 28)),
        designFirstStep: DesignFirstStep.build,
        block: const FeedbackBlock(
          blockerId: 'bigger-text',
          isAwaitingReview: true,
          aheadCount: 0,
        ),
      );
      await openFeedback(
        tester,
        screen: screen,
        service: sampleFeedbackService(received: [blocker, blocked]),
      );
      expect(find.text('Blocked 1'), findsOneWidget);
      expect(find.text('Needs you 1'), findsOneWidget);
      expect(
        find.text('Blocked on your review of: ${blocker.message}'),
        findsOneWidget,
      );
      await tester.tap(find.text(blocked.message).first);
      await tester.pumpAndSettle();
      expect(find.text('Blocked on your review of'), findsOneWidget);
      expect(
        find.widgetWithText(FeedbackStatusChip, 'Waiting'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await updateScreenshot(tester, 'feedback-blocked-$name');

      await tester.tap(find.widgetWithText(TextButton, blocker.message));
      await tester.pumpAndSettle();
      expect(find.text('Blocked on your review of'), findsNothing);
      expect(
        find.text('Review what was built under Needs you.'),
        findsOneWidget,
      );
    });

    testWidgetsAtScreenshotMoment(
      'a waiting item is blocked on another, then unblocked '
      '($name)',
      (tester) async {
        final blocker = ReceivedFeedback(
          id: 'dart-port',
          app: 'workbench',
          message: 'Port the feedback service to Dart.',
          sentAt: ago(const Duration(minutes: 40)),
          platform: 'macOS 1440x900',
          status: FeedbackStatus.waiting,
          hasScreenshot: false,
        );
        ReceivedFeedback cleanup({FeedbackBlock? block}) => ReceivedFeedback(
          id: 'node-cleanup',
          app: 'workbench',
          message: 'Delete the two old Node files.',
          sentAt: ago(const Duration(minutes: 35)),
          platform: 'macOS 1440x900',
          status: block == null
              ? FeedbackStatus.waiting
              : FeedbackStatus.blocked,
          hasScreenshot: false,
          block: block,
        );
        final posted = <String>[];
        await openFeedback(
          tester,
          screen: screen,
          service: sampleFeedbackService(
            received: [blocker, cleanup()],
            onBlockPosted: (request) =>
                posted.add('${request.url.path} ${request.body}'),
          ),
        );
        await tester.tap(find.text(cleanup().message).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Block on another'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ListTile, blocker.message));
        await tester.enterText(
          find.byType(TextField).last,
          'The new server has to be on main first.',
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await updateScreenshot(tester, 'feedback-block-dialog-$name');
        await tester.tap(find.widgetWithText(TextButton, 'Block'));
        await tester.pumpAndSettle();
        expect(posted.single, startsWith('/feedback/node-cleanup/block '));
        expect(posted.single, contains('"onId":"dart-port"'));

        await tester.pumpWidget(const SizedBox());
        await openFeedback(
          tester,
          screen: screen,
          service: sampleFeedbackService(
            received: [
              blocker,
              cleanup(
                block: const FeedbackBlock(
                  blockerId: 'dart-port',
                  isAwaitingReview: false,
                  aheadCount: 0,
                  recorded: [
                    RecordedBlocker(
                      feedbackId: 'dart-port',
                      reason: 'The new server has to be on main first.',
                      isOpen: true,
                    ),
                  ],
                ),
              ),
            ],
            onBlockPosted: (request) => posted.add(request.url.path),
          ),
        );
        await tester.tap(find.text(cleanup().message).first);
        await tester.pumpAndSettle();
        expect(
          find.text('The new server has to be on main first.'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await updateScreenshot(tester, 'feedback-blocked-on-item-$name');
        await tester.tap(find.text('Unblock'));
        await tester.pumpAndSettle();
        expect(posted.last, '/feedback/node-cleanup/unblock');
      },
    );

    testWidgetsAtScreenshotMoment(
      'an item blocked on several says which are still open and '
      'drops one ($name)',
      (tester) async {
        ReceivedFeedback other(
          String id,
          String message,
          FeedbackStatus status,
        ) => ReceivedFeedback(
          id: id,
          app: 'workbench',
          message: message,
          sentAt: ago(const Duration(minutes: 40)),
          platform: 'macOS 1440x900',
          status: status,
          hasScreenshot: false,
        );
        final port = other(
          'dart-port',
          'Port the feedback service to Dart.',
          FeedbackStatus.resolved,
        );
        final estimates = other(
          'estimates',
          'Estimates should follow what the factory will do.',
          FeedbackStatus.waiting,
        );
        final load = other(
          'load-times',
          'Train times should count the load on the Mac.',
          FeedbackStatus.waiting,
        );
        final bays = other(
          'bay-count',
          'Show how many bays are held.',
          FeedbackStatus.waiting,
        );
        final blocked = ReceivedFeedback(
          id: 'node-cleanup',
          app: 'workbench',
          message: 'Delete the two old Node files.',
          sentAt: ago(const Duration(minutes: 35)),
          platform: 'macOS 1440x900',
          status: FeedbackStatus.blocked,
          hasScreenshot: false,
          block: const FeedbackBlock(
            blockerId: 'estimates',
            isAwaitingReview: false,
            aheadCount: 0,
            recorded: [
              RecordedBlocker(
                feedbackId: 'dart-port',
                reason: 'The new server has to be on main first.',
                isOpen: false,
              ),
              RecordedBlocker(
                feedbackId: 'estimates',
                reason: 'It changes the same estimates.',
                isOpen: true,
              ),
              RecordedBlocker(
                feedbackId: 'load-times',
                reason: 'It needs the load-aware times.',
                isOpen: true,
              ),
            ],
          ),
        );
        final posted = <String>[];
        await openFeedback(
          tester,
          screen: screen,
          service: sampleFeedbackService(
            received: [port, estimates, load, bays, blocked],
            onBlockPosted: (request) =>
                posted.add('${request.url.path} ${request.body}'),
          ),
        );
        expect(
          find.text('Blocked on 2 items: ${estimates.message}'),
          findsOneWidget,
        );
        await tester.tap(find.text(blocked.message).first);
        await tester.pumpAndSettle();
        expect(find.text('Blocked on 2 of 3 items'), findsOneWidget);
        expect(find.text('Resolved'), findsWidgets);
        expect(find.text('It needs the load-aware times.'), findsOneWidget);
        expect(find.text('Block on another'), findsOneWidget);
        expect(find.text('Unblock all'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await updateScreenshot(tester, 'feedback-blocked-on-several-$name');

        await tester.tap(find.byTooltip('Stop waiting for this one').last);
        await tester.pumpAndSettle();
        expect(
          posted.single,
          '/feedback/node-cleanup/unblock {"onId":"load-times"}',
        );
      },
    );

    testWidgetsAtScreenshotMoment(
      'an item of unsure place asks which session takes it, and one '
      'tap answers ($name)',
      (tester) async {
        final unplaced = ReceivedFeedback(
          id: '5a1c0ffe-0000-4000-8000-000000000000',
          app: 'workbench',
          message: 'Sync button label is unclear. Say what it syncs.',
          sentAt: ago(const Duration(seconds: 20)),
          platform: 'macOS 1440x900',
          status: FeedbackStatus.waiting,
          hasScreenshot: true,
        );
        final bool isPhone = !name.startsWith('mac');
        final posted = <String>[];
        final List<int> openCounts = await openFeedback(
          tester,
          screen: screen,
          service: sampleFeedbackService(
            received: [...received, unplaced],
            questions: [
              {
                'sessionId': unplaced.id,
                'id': 'routing-1',
                'title': 'Feedback 5a1c0ffe',
                'askedAt': ago(const Duration(seconds: 5))
                    .toUtc()
                    .toIso8601String(),
                'defaultsAt': screenshotMoment
                    .add(const Duration(seconds: 115))
                    .toUtc()
                    .toIso8601String(),
                'context':
                    'It may be on the screen a session is changing, but the '
                    'message does not say which button.',
                'questions': [
                  {
                    'question': 'Which session should fix "Sync button label is unclear"?',
                    'header': 'Route',
                    'multiSelect': false,
                    'options': [
                      {
                        'label': 'Its own session',
                        'description': 'Starts clean. Costs one more session.',
                      },
                      {
                        'label': 'With: ${started.headline}',
                        'description':
                            'Possibly the same screen. 2 steps left.',
                      },
                    ],
                  },
                ],
              },
            ],
            onAnswerPosted: (answer) => posted.add(answer.body),
          ),
        );
        expect(openCounts.last, 4);
        if (isPhone) {
          await updateScreenshot(tester, 'feedback-routing-list-$name');
          await tester.tap(find.textContaining('Which session should fix'));
          await tester.pumpAndSettle();
        }
        await tester.pump(const Duration(milliseconds: 50));
        await tester.loadImages();

        expect(find.text('Where should this go?'), findsOneWidget);
        expect(find.textContaining('it gets its own session.'), findsOneWidget);
        expectNothingElseCutOff(tester);
        await updateScreenshot(tester, 'feedback-routing-$name');

        await tester.tap(find.text('With: ${started.headline}'));
        await tester.pump(const Duration(seconds: 1));

        expect(posted.single, contains('"With: ${started.headline}"'));
        expect(openCounts.last, 4);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgetsAtScreenshotMoment(
      'feedback given to a session at work names what it is on '
      'and links there ($name)',
      (tester) async {
        final onIt = ReceivedFeedback(
          id: 'chart-caption',
          app: 'workbench',
          message: 'Match the chart caption to the room there is for it.',
          sentAt: ago(const Duration(minutes: 12)),
          platform: 'iOS 430x932',
          status: FeedbackStatus.working,
          hasScreenshot: false,
          startedAt: ago(const Duration(minutes: 11)),
          progress: FeedbackProgress(
            step: 'Running workbench tests',
            updatedAt: ago(const Duration(seconds: 20)),
          ),
        );
        ReceivedFeedback given({required bool isUnread}) => ReceivedFeedback(
          id: 'say-which-session',
          app: 'workbench',
          message: 'Say which one it was given to and link us there.',
          sentAt: ago(const Duration(minutes: 3)),
          platform: 'iOS 430x932',
          status: FeedbackStatus.working,
          hasScreenshot: false,
          startedAt: ago(const Duration(minutes: 2)),
          sharedSession: SharedFeedbackSession(
            feedbackId: onIt.id,
            isUnread: isUnread,
            reason: 'Shares the chart caption.',
          ),
          progress: FeedbackProgress(
            step: isUnread
                ? 'Given to a session already at work, which reads it next'
                : 'Reading the feedback status',
            updatedAt: ago(const Duration(minutes: 1)),
          ),
        );

        for (final isUnread in [true, false]) {
          final waiting = given(isUnread: isUnread);
          await openFeedback(
            tester,
            screen: screen,
            service: sampleFeedbackService(received: [onIt, waiting]),
          );
          if (isUnread) {
            expect(
              find.text('Given to the session on: ${onIt.message}'),
              findsOneWidget,
            );
          }
          await tester.tap(find.text(waiting.message).first);
          await tester.pumpAndSettle();
          expect(
            find.text(isUnread ? 'Given to the session on' : 'Same session as'),
            findsOneWidget,
          );
          expect(find.text('Shares the chart caption.'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await updateScreenshot(
            tester,
            'feedback-${isUnread ? 'given' : 'sharing'}-session-$name',
          );

          await tester.tap(find.widgetWithText(TextButton, onIt.message));
          await tester.pumpAndSettle();
          expect(find.text('Running workbench tests'), findsWidgets);
          expect(find.text('Same session as'), findsNothing);
          await tester.pumpWidget(const SizedBox());
        }
      },
    );

    testWidgetsAtScreenshotMoment(
      'items worked as one show as one group and one page, and '
      'can be split ($name)',
      (tester) async {
        final lead = ReceivedFeedback(
          id: 'factory-model',
          app: 'workbench',
          message: 'The factory model does not cohere.',
          sentAt: ago(const Duration(minutes: 25)),
          platform: 'iOS 430x932',
          status: FeedbackStatus.working,
          hasScreenshot: false,
          startedAt: ago(const Duration(minutes: 22)),
          progress: FeedbackProgress(
            step: 'Running workbench tests',
            updatedAt: ago(const Duration(seconds: 20)),
            plan: [
              PlanStep(
                title: 'Free a bay when a change ships',
                doneAt: ago(const Duration(minutes: 8)),
                item: 'factory-model',
              ),
              const PlanStep(
                title: 'Draw the train lanes',
                item: 'train-widget',
              ),
              const PlanStep(title: 'Update the docs', item: 'factory-model'),
              const PlanStep(title: 'Ship both'),
            ],
          ),
        );
        final joined = ReceivedFeedback(
          id: 'train-widget',
          app: 'workbench',
          message: 'Give the release train its own widget on Factory.',
          sentAt: ago(const Duration(minutes: 14)),
          platform: 'iOS 430x932',
          status: FeedbackStatus.working,
          hasScreenshot: false,
          startedAt: ago(const Duration(minutes: 13)),
          joint: JointWorkLink(
            withId: lead.id,
            at: ago(const Duration(minutes: 6)),
            reason: 'Merged into one session.',
          ),
        );
        final split = <String>[];
        await openFeedback(
          tester,
          screen: screen,
          service: sampleFeedbackService(
            received: [lead, joined],
            onSplitPosted: (request) => split.add(request.url.path),
          ),
        );
        expect(find.text('One piece of work · 2 items'), findsOneWidget);
        expect(_itemsUnderWay(tester), 2);
        if (screen == EScreenFixture.ethansIphone) {
          await updateScreenshot(tester, 'feedback-joint-list-$name');
        }

        await tester.tap(find.text(joined.message).first);
        await tester.pumpAndSettle();
        expect(find.text('One piece of work'), findsOneWidget);
        expect(find.text('One plan  ·  1 of 4 done'), findsOneWidget);
        expect(find.text('Merged into one session.'), findsWidgets);
        expect(
          find.text(
            'One session is building these as one change, and they ship '
            'together. If you split them, the item that joined goes back to '
            'Waiting and gets its own session.',
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.loadImages();
        await updateScreenshot(tester, 'feedback-joint-work-$name');

        await tester.ensureVisible(find.text('Split them'));
        await tester.tap(find.text('Split them'));
        await tester.pumpAndSettle();
        expect(split, ['/feedback/train-widget/split']);

        final alsoJoined = ReceivedFeedback(
          id: 'train-colors',
          app: 'workbench',
          message: 'Color the train by what it carries.',
          sentAt: ago(const Duration(minutes: 12)),
          platform: 'iOS 430x932',
          status: FeedbackStatus.working,
          hasScreenshot: false,
          startedAt: ago(const Duration(minutes: 11)),
          joint: JointWorkLink(
            withId: lead.id,
            at: ago(const Duration(minutes: 5)),
          ),
        );
        await tester.pumpWidget(const SizedBox());
        await openFeedback(
          tester,
          screen: screen,
          service: sampleFeedbackService(received: [lead, joined, alsoJoined]),
        );
        await tester.tap(find.text(joined.message).first);
        await tester.pumpAndSettle();
        expect(
          find.text(
            'One session is building these as one change, and they ship '
            'together. If you split them, the items that joined go back to '
            'Waiting and each gets its own session.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgetsAtScreenshotMoment(
      'feedback whose session stopped needs the user ($name)',
      (tester) async {
        final stopped = ReceivedFeedback(
          id: 'stopped',
          app: 'workouts',
          message: 'The rest timer is late after I lock the phone.',
          sentAt: ago(const Duration(hours: 2)),
          platform: 'iOS 430x932',
          status: FeedbackStatus.stopped,
          hasScreenshot: false,
          startedAt: ago(const Duration(minutes: 50)),
          progress: FeedbackProgress(
            step: 'Stopped without resolving it',
            // The screen reads these as ages, so they count from this test's
            // start: an age from the suite's start grows while earlier tests run.
            updatedAt: screenshotMoment.subtract(const Duration(minutes: 20)),
            stoppedAt: screenshotMoment.subtract(const Duration(minutes: 20)),
            plan: const [
              PlanStep(title: 'Make the timer run late'),
              PlanStep(title: 'Schedule it with the system'),
            ],
            diary: [
              SessionSentence(
                at: ago(const Duration(minutes: 20)),
                text: 'I could not make it happen. Which phone was it on?',
              ),
            ],
            spans: [
              ActivitySpan(
                activity: SessionActivity.reading,
                startedAt: ago(const Duration(minutes: 50)),
              ),
              ActivitySpan(
                activity: SessionActivity.running,
                startedAt: ago(const Duration(minutes: 35)),
              ),
            ],
          ),
        );
        await openFeedback(
          tester,
          screen: screen,
          canFollowUp: true,
          service: sampleFeedbackService(received: [started, stopped]),
        );
        expect(find.text('Needs you 1'), findsOneWidget);
        expect(_itemsUnderWay(tester), 1);
        await tester.tap(find.text(stopped.message).first);
        await tester.pumpAndSettle();
        expect(find.text('20m ago.'), findsOneWidget);
        expect(find.text('Resume'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await updateScreenshot(tester, 'feedback-stopped-$name');
      },
    );
  }

  final talkedAbout = ReceivedFeedback(
    id: 'talked-about',
    app: 'workouts',
    message: 'Let me cut the last 15 minutes from a session.',
    sentAt: ago(const Duration(hours: 9)),
    platform: 'iOS 430x932',
    status: FeedbackStatus.resolved,
    hasScreenshot: true,
    pictures: const [
      FeedbackMessagePicture(label: 'Picture', file: 'message_talked_0'),
    ],
    startedAt: ago(const Duration(hours: 8)),
    resolvedAt: ago(const Duration(hours: 7)),
    resolution: 'Cut opens a sheet with minutes back or a time of day.',
    conversation: [
      FeedbackMessage(
        id: 'question',
        author: FeedbackAuthor.claude,
        text: 'Should cut time also lose its heart rate?',
        at: ago(const Duration(hours: 8)),
      ),
      FeedbackMessage(
        id: 'answer',
        author: FeedbackAuthor.user,
        text: 'Yes, but keep the sets',
        at: ago(const Duration(hours: 8)),
      ),
      FeedbackMessage(
        id: 'typed',
        author: FeedbackAuthor.user,
        text: 'Make it more generic: how many minutes, or since when.',
        at: ago(const Duration(hours: 7, minutes: 30)),
        pictures: const [
          FeedbackMessagePicture(label: 'Picture', file: 'message_a_0'),
        ],
      ),
      FeedbackMessage(
        id: 'reply',
        author: FeedbackAuthor.claude,
        text:
            'The button is now just **Cut**, and it opens a sheet for '
            'choosing what to cut.\n\n'
            '- **Minutes back:** 5, 10, 15 or your own number.\n'
            '- **Since:** a time of day, no earlier than the start.\n'
            '- **Timeline:** drag over the heart rate to choose a stretch.\n\n'
            'Logged sets stay whatever you cut. I checked it with a session '
            'of 52 minutes on the iPhone size.',
        at: ago(const Duration(hours: 7)),
      ),
    ],
  );

  for (final (name, screen) in [
    ('iphone', EScreenFixture.ethansIphone),
    ('mac', EScreenFixture.macWindow(width: 1100, height: 1000)),
  ].drawnThisRun) {
    testWidgetsAtScreenshotMoment(
      'an item keeps its conversation, and takes a follow-up '
      'with marked pictures ($name)',
      (tester) async {
        screen.apply(tester);
        final SampleCheckouts checkouts = (await tester.runAsync(
          SampleCheckouts.create,
        ))!;
        addTearDown(checkouts.delete);
        addTearDown(() => tester.pumpWidget(const SizedBox()));
        final followUps = <Map<String, dynamic>>[];
        final navigatorKey = GlobalKey<NavigatorState>();
        final FeedbackService service = sampleFeedbackService(
          received: [talkedAbout, resolvedThisWeek],
          onFollowUpSent: (request) {
            expect(request.url.path, startsWith('/feedback/talked-about/'));
            followUps.add(jsonDecode(request.body) as Map<String, dynamic>);
          },
        );
        await tester.pumpWidget(
          EApp(
            displayName: 'Workbench',
            navigatorKey: navigatorKey,
            theme: ETheme.material3Dark,
            aroundRoutes: (routes) => SendFeedbackAnywhere(
              appName: 'Workbench',
              outbox: _InstantOutbox(service),
              navigatorKey: navigatorKey,
              routes: routes,
            ),
            home: FeedbackScreen(
              feed: ReceivedFeedbackFeed(service),
              trigger: sampleDeployTrigger(checkouts.projects),
              rememberedSyncApps: RememberedSyncApps(
                directory: () async => checkouts.flutterRoot,
              ),
            ),
          ),
        );
        final Finder lastSaid = find.text(
          'Claude: The button is now just Cut, and it opens a sheet for '
          'choosing what to cut.',
        );
        await tester.pumpUntil(
          () => lastSaid.evaluate().isNotEmpty,
          what: 'the list shows what was said last',
        );
        expect(lastSaid, findsOneWidget);
        if (name == 'iphone') {
          await updateScreenshot(tester, 'conversation-list-$name');
          await tester.tap(find.textContaining('workouts · ').first);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
        }
        await tester.pump(const Duration(milliseconds: 50));
        await tester.loadImages();
        // The screenshot and the pasted picture it was sent with, then the one
        // said since.
        expect(find.byTooltip('Enlarge the screenshot'), findsNWidgets(3));
        expect(find.text('Yes, but keep the sets'), findsOneWidget);
        await tester.ensureVisible(find.text('Show all'));
        await tester.pump();
        await updateScreenshot(tester, 'conversation-$name');
        await tester.tap(find.text('Show all'));
        await tester.pump();
        expect(find.textContaining('of 52 minutes'), findsOneWidget);
        expect(find.text('Show less'), findsOneWidget);

        await tester.ensureVisible(find.text('Follow up'));
        await tester.pump();
        await tester.tap(find.text('Follow up'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.textContaining('This reopens it'), findsOneWidget);
        // The device's own picture chooser cannot open in a test.
        final FollowUpComposer opened = tester.widget(
          find.byType(FollowUpComposer),
        );
        Navigator.of(tester.element(find.byType(FollowUpComposer))).pop();
        await tester.pump(const Duration(milliseconds: 400));
        showDialog<void>(
          context: navigatorKey.currentContext!,
          builder: (_) => FollowUpComposer(
            feedback: opened.feedback,
            outbox: opened.outbox,
            pickPictures: () async => [
              for (final picture in ['phone', 'mac'])
                File('test/support/pictures/$picture.png').readAsBytesSync(),
            ],
          ),
        ).ignore();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.enterText(
          find.descendant(
            of: find.byType(FollowUpComposer),
            matching: find.byType(TextField),
          ),
          'Now the sheet covers the clock.',
        );
        await tester.runAsync(() => tester.tap(find.text('Add pictures')));
        await tester.pumpUntil(
          () => find.byTooltip('Mark up picture 2').evaluate().isNotEmpty,
          what: 'the second picture is added',
        );
        await tester.tap(find.byTooltip('Mark up picture 1'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        final Rect canvas = tester.getRect(
          find.byKey(const ValueKey('markup canvas')),
        );
        await tester.dragFrom(
          canvas.topLeft + const Offset(20, 40),
          const Offset(120, 60),
        );
        await tester.pump();
        await tester.enterText(find.byType(TextFormField), 'This part');
        await tester.tap(find.text('Done'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.loadImages();
        expect(tester.takeException(), isNull);
        await updateScreenshot(tester, 'follow-up-$name');

        await tester.runAsync(() => tester.tap(find.text('Send')));
        await tester.pumpUntil(
          () => find.byType(FollowUpComposer).evaluate().isEmpty,
          what: 'the composer closes',
        );
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(FollowUpComposer), findsNothing);
        final Map<String, dynamic> sent = followUps.single;
        expect(sent['text'], 'Now the sheet covers the clock.');
        final pictures = sent['pictures'] as List<dynamic>;
        expect(pictures, hasLength(2));
        final marked = pictures.first as Map<String, dynamic>;
        expect(marked['markedPngBase64'], isNotNull);
        expect(jsonEncode(marked['markup']), contains('This part'));
        expect((pictures.last as Map<String, dynamic>)['markup'], isNull);
      },
    );
  }

  testWidgetsAtScreenshotMoment(
    'app icons stay on the list with the Mac asleep',
    (tester) async {
      EScreenFixture.ethansIphone.apply(tester);
      final SampleCheckouts checkouts = (await tester.runAsync(
        SampleCheckouts.create,
      ))!;
      addTearDown(checkouts.delete);
      addTearDown(() => tester.pumpWidget(const SizedBox()));

      List<int> iconSizes() => [
        for (final tile in tester.widgetList<ProjectAppIconTile>(
          find.byType(ProjectAppIconTile),
        ))
          ?tile.iconPngBytes?.length,
      ];

      /// Opens the app afresh.
      Future<void> openList({required bool isMacAsleep}) async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          EApp(
            displayName: 'Workbench',
            home: FeedbackScreen(
              feed: ReceivedFeedbackFeed(
                sampleFeedbackService(
                  received: [
                    for (final app in [
                      'books',
                      'finances',
                      'health',
                      'workouts',
                    ])
                      ReceivedFeedback(
                        id: app,
                        app: app,
                        message: 'About $app',
                        sentAt: ago(const Duration(hours: 1)),
                        platform: 'iOS 430x932',
                        status: FeedbackStatus.waiting,
                        hasScreenshot: false,
                      ),
                  ],
                ),
              ),
              trigger: sampleDeployTrigger(
                checkouts.projects,
                isMacAsleep: isMacAsleep,
              ),
              rememberedSyncApps: RememberedSyncApps(
                directory: () async => checkouts.flutterRoot,
              ),
            ),
          ),
        );
        await tester.pumpUntil(
          () => find.textContaining('About books').evaluate().isNotEmpty,
          what: 'the list shows',
        );
      }

      await openList(isMacAsleep: true);
      expect(iconSizes(), isEmpty);

      await openList(isMacAsleep: false);
      final remembered = File('${checkouts.flutterRoot.path}/synced_apps.json');
      await tester.pumpUntil(
        () => iconSizes().isNotEmpty && remembered.existsSync(),
        what: 'the icons are listed and kept',
      );
      final List<int> listed = iconSizes();

      await openList(isMacAsleep: true);
      await tester.pumpUntil(
        () => iconSizes().isNotEmpty,
        what: 'the kept icons show',
      );
      expect(iconSizes(), listed);
    },
  );

  testWidgetsAtScreenshotMoment(
    'the question holding up the most work comes first',
    (tester) async {
      Map<String, Object?> asked(String id, int minutesAgo, int? stepsHeldUp) =>
          {
            'sessionId': id,
            'id': id,
            'title': id,
            'askedAt': ago(Duration(minutes: minutesAgo))
                .toUtc()
                .toIso8601String(),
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
          tester.getTopLeft(find.textContaining('$title ·')).dy,
      ];
      expect(tops, [...tops]..sort());
      expect(find.text('4 steps held up'), findsOneWidget);
      expect(find.textContaining('held up'), findsOneWidget);
      await updateScreenshot(tester, 'feedback-order-iphone14promax');
    },
  );

  testWidgetsAtScreenshotMoment('a very long request is shown to its end', (
    tester,
  ) async {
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

  testWidgetsAtScreenshotMoment(
    'a number typed outside the box picks nothing',
    (tester) async {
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
      expect(posted, isEmpty);
    },
  );

  testWidgetsAtScreenshotMoment('a question shows even with no feedback yet', (
    tester,
  ) async {
    await openFeedback(
      tester,
      screen: EScreenFixture.macWindow(width: 1440, height: 900),
      service: sampleFeedbackService(questions: [replyQuestion]),
    );
    expect(find.text('Should I deploy it?'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  for (final (device, screen) in [
    ('iphone', EScreenFixture.ethansIphone),
    ('mac', EScreenFixture.macWindow(width: 1440, height: 900)),
  ].drawnThisRun) {
    testWidgetsAtScreenshotMoment(
      'work is listed under its Factory stage on $device',
      (tester) async {
        ReceivedFeedback atWork(
          String id,
          String summary, {
          FeedbackStatus status = FeedbackStatus.working,
          DateTime? shippedAt,
          bool isShipmentLanded = false,
        }) => ReceivedFeedback(
          id: id,
          app: 'workbench',
          message: summary,
          summary: summary,
          sentAt: ago(const Duration(hours: 1)),
          platform: 'iOS 430x932',
          status: status,
          hasScreenshot: false,
          startedAt: ago(const Duration(minutes: 50)),
          shippedAt: shippedAt,
          landed: isShipmentLanded ? const LandedShipment() : null,
        );
        final merging = atWork(
          'merging0',
          'The chip should match the Factory.',
          shippedAt: ago(const Duration(minutes: 4)),
        );
        await openFeedback(
          tester,
          screen: screen,
          testingIds: ['testing0'],
          service: sampleFeedbackService(
            received: [
              atWork(
                'waiting0',
                'Sort the resolved items.',
                status: FeedbackStatus.waiting,
              ),
              ReceivedFeedback(
                id: 'blocked0',
                app: 'workbench',
                message: 'Link each card to its stage.',
                sentAt: ago(const Duration(hours: 1)),
                platform: 'iOS 430x932',
                status: FeedbackStatus.blocked,
                hasScreenshot: false,
                block: const FeedbackBlock(
                  blockerId: 'working0',
                  isAwaitingReview: false,
                  aheadCount: 0,
                ),
              ),
              atWork('working0', 'Name the stage on the card.'),
              atWork('testing0', 'Count the tests as they run.'),
              merging,
              atWork(
                'deploying',
                'Show the deploy on its way.',
                shippedAt: ago(const Duration(minutes: 9)),
                isShipmentLanded: true,
              ),
              atWork(
                'stopped0',
                'Keep the scroll position.',
                status: FeedbackStatus.stopped,
              ),
            ],
          ),
        );
        final List<String> headings = [
          'Needs you 1',
          'Waiting 1',
          'Blocked 1',
          'Working 1',
          'Testing 1',
          'Merging 1',
          'Deploying 1',
        ];
        final List<double> headingTops = [
          for (final heading in headings)
            tester.getTopLeft(find.text(heading, skipOffstage: false)).dy,
        ];
        expect(headingTops, [...headingTops]..sort());
        // Only what waits on the user says so on its row; a section names the
        // stage of the rest.
        expect(
          find.descendant(
            of: find.byType(InboxList),
            matching: find.byType(FeedbackStatusChip),
          ),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(FeedbackStatusChip, 'Stopped'),
          findsWidgets,
        );
        expect(tester.takeException(), isNull);
        await updateScreenshot(tester, 'feedback-stages-$device');
        await tester.tap(find.text(merging.summary!).first);
        await tester.pumpAndSettle();
        expect(find.byType(LiveTrain), findsOneWidget);
        expect(
          find.text('A session has it, and has not reported a step.'),
          findsNothing,
        );
        await updateScreenshot(tester, 'feedback-stages-open-$device');
      },
    );
  }

  testWidgetsAtScreenshotMoment(
    'the phone lists what waits before what is being built, and opens one',
    (tester) async {
      final List<int> openCounts = await openFeedback(
        tester,
        screen: EScreenFixture.ethansIphone,
        service: sampleFeedbackService(received: received),
      );
      expect(_itemsUnderWay(tester), 3);
      expect(openCounts, [3]);
      expect(
        tester.getTopLeft(find.text(waitingLongest.message)).dy,
        lessThan(tester.getTopLeft(find.text('Screenshot only')).dy),
      );
      expect(
        tester.getTopLeft(find.text('Screenshot only')).dy,
        lessThan(tester.getTopLeft(find.text(started.summary!)).dy),
      );
      expectNothingElseCutOff(tester);
      await updateScreenshot(tester, 'feedback-iphone14promax');

      await tester.tap(find.text(waitingLongest.message));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.loadImages();
      // Where it was seen, without the sender's screen size.
      expect(find.text('iOS'), findsOneWidget);
      expect(find.textContaining('430x932'), findsNothing);
      expectNothingElseCutOff(tester);
      await updateScreenshot(tester, 'feedback-detail-iphone14promax');

      // The screenshot is shown whole, with the note on its mark beside it.
      final Rect picture = tester.getRect(
        find.descendant(
          of: find.byType(AnnotatedPicture),
          matching: find.byType(Image),
        ),
      );
      final Rect note = tester.getRect(find.text('The timer covers this row'));
      expect(picture.height, greaterThanOrEqualTo(240));
      expect(note.left, greaterThan(picture.right));
      expect(find.textContaining('Sent '), findsAtLeast(1));
      expect(find.textContaining(' ago'), findsNothing);
      await tester.tap(find.byType(AnnotatedPicture));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.loadImages();
      final Finder enlarged = find.byType(QuestionPictureViewer);
      expect(
        tester
            .getSize(
              find.descendant(of: enlarged, matching: find.byType(Image)),
            )
            .height,
        greaterThan(500),
      );
      expect(
        find.descendant(
          of: enlarged,
          matching: find.text('1. The timer covers this row'),
        ),
        findsOneWidget,
      );
      expectNothingElseCutOff(tester);
      await updateScreenshot(tester, 'feedback-enlarged-iphone14promax');
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(enlarged, findsNothing);
    },
  );

  testWidgetsAtScreenshotMoment(
    'the Mac shows the first in the queue until another is selected',
    (tester) async {
      await openFeedback(
        tester,
        screen: EScreenFixture.macWindow(width: 1440, height: 900),
        service: sampleFeedbackService(received: received),
      );
      expect(find.text(started.summary!), findsOneWidget);
      expect(find.text(started.message), findsOneWidget);

      // A resolved row says what changed in short; the detail has it in full.
      await tester.tap(find.text(resolvedThisWeek.changeSummary!));
      await tester.pump();
      expect(find.text(resolvedThisWeek.resolution!), findsOneWidget);
      expect(find.text(resolvedThisWeek.message), findsOneWidget);

      await tester.tap(find.text(waitingLongest.message));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.loadImages();
      expectNothingElseCutOff(tester);
      await tester.pump(const Duration(seconds: 1));
      await updateScreenshot(tester, 'feedback-mac');
    },
  );

  ReceivedFeedback fixed(
    String app,
    String changeSummary, {
    required Duration resolved,
    required int added,
    required int removed,
    String? resolution,
  }) => ReceivedFeedback(
    id: 'fixed-$app',
    app: app,
    message: 'The rest timer covers the last set. Put it out of the way.',
    sentAt: ago(const Duration(hours: 9)),
    platform: 'iOS 430x932',
    status: FeedbackStatus.resolved,
    hasScreenshot: true,
    startedAt: ago(const Duration(hours: 8)),
    resolvedAt: ago(resolved),
    changeSummary: changeSummary,
    resolution: resolution ?? changeSummary,
    hasAfterScreenshot: true,
    changeCounts: FeedbackChangeCounts(
      commitCount: 1,
      repoCount: 1,
      added: added,
      removed: removed,
    ),
  );

  /// One running item with a diff so far, and resolved ones with pictures too.
  List<ReceivedFeedback> sized() => [
    ReceivedFeedback(
      id: 'running',
      app: 'workouts',
      message: 'Today should show the quick-dos the notifications will send',
      sentAt: ago(const Duration(minutes: 40)),
      platform: 'iOS 430x932',
      status: FeedbackStatus.working,
      hasScreenshot: true,
      startedAt: ago(const Duration(minutes: 30)),
      progress: FeedbackProgress(
        step: 'Running tests',
        updatedAt: ago(const Duration(seconds: 20)),
        plan: const [PlanStep(title: 'Store graded complaints')],
      ),
      changeCounts: const FeedbackChangeCounts(
        commitCount: 0,
        repoCount: 1,
        added: 388,
        removed: 45,
      ),
    ),
    fixed(
      'books',
      'The reading timer now sits under the cover, not over it.',
      resolved: const Duration(minutes: 23),
      added: 87,
      removed: 52,
      resolution:
          'Moved the reading timer below the cover and gave it its own line, '
          'so the title is never covered. Analyzer and tests pass.',
    ),
    fixed(
      'finances',
      'Category totals line up with their names again.',
      resolved: const Duration(minutes: 34),
      added: 31,
      removed: 28,
    ),
  ];

  for (final (name, screen) in [
    ('iphone14promax', EScreenFixture.ethansIphone),
    ('mac', EScreenFixture.macWindow(width: 1150, height: 1000)),
    ('mac-narrow', EScreenFixture.macWindow(width: 900, height: 700)),
  ].drawnThisRun) {
    testWidgetsAtScreenshotMoment(
      'rows and heading size the diff and picture the fix, $name',
      (tester) async {
        final List<ReceivedFeedback> shown = sized();
        await openFeedback(
          tester,
          screen: screen,
          service: sampleFeedbackService(
            received: shown,
            changes: {
              'commits': <Object?>[],
              'repos': [
                {
                  'repo': 'Flutter/books',
                  'diff':
                      'diff --git a/lib/timer.dart b/lib/timer.dart\n'
                      '--- a/lib/timer.dart\n+++ b/lib/timer.dart\n'
                      '@@ -1 +1 @@\n-over\n+under',
                },
              ],
            },
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.loadImages();
        expect(find.byType(ChangedLinesButton), findsNWidgets(3));
        expect(find.byType(FeedbackBeforeAfterThumbnails), findsNWidgets(2));
        expectNothingElseCutOff(tester);
        await updateScreenshot(tester, 'feedback-diffs-list-$name');

        // A running row's size opens its diff without selecting the row.
        await tester.tap(find.byType(ChangedLinesButton).first);
        await tester.pumpAndSettle();
        expect(find.text('Changes for this feedback'), findsOneWidget);
        expect(find.text('Not on main yet'), findsOneWidget);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();

        await tester.tap(find.byType(FeedbackBeforeAfterThumbnails).first);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.loadImages();
        expect(find.byType(EBeforeAfterImageCompare), findsOneWidget);
        expectNothingElseCutOff(tester);
        await updateScreenshot(tester, 'feedback-diffs-compare-$name');
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();

        await tester.tap(find.text(shown[1].changeSummary!));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.loadImages();
        expect(find.widgetWithText(TextButton, 'Changes'), findsOneWidget);
        expect(
          find.widgetWithText(TextButton, 'Before / after'),
          findsOneWidget,
        );
        expectNothingElseCutOff(tester);
        await updateScreenshot(tester, 'feedback-diffs-detail-$name');
      },
    );
  }

  testWidgetsAtScreenshotMoment(
    'the narrowest two-pane window cuts nothing off',
    (tester) async {
      await openFeedback(
        tester,
        screen: EScreenFixture.macWindow(width: 900, height: 700),
        service: sampleFeedbackService(received: received),
      );
      expectNothingElseCutOff(tester);
    },
  );

  testWidgetsAtScreenshotMoment(
    'with no question it leads with what Claude is on',
    (tester) async {
      await openFeedback(
        tester,
        screen: EScreenFixture.ethansIphone,
        service: sampleFeedbackService(received: [started]),
      );
      expect(_itemsUnderWay(tester), 1);
      expect(find.textContaining('Needs you '), findsNothing);
      expectNothingElseCutOff(tester);
    },
  );

  testWidgetsAtScreenshotMoment('all done reads as done', (tester) async {
    final List<int> openCounts = await openFeedback(
      tester,
      screen: EScreenFixture.ethansIphone,
      service: sampleFeedbackService(received: [resolvedThisWeek]),
    );
    expect(find.text('Nothing needs you'), findsOneWidget);
    expect(find.text('Resolved'), findsAtLeast(1));
    expect(openCounts, isEmpty);
    expectNothingElseCutOff(tester);
  });

  testWidgetsAtScreenshotMoment(
    'before any feedback it says how to send some',
    (tester) async {
      await openFeedback(
        tester,
        screen: EScreenFixture.ethansIphone,
        service: sampleFeedbackService(),
      );
      expect(find.text('No feedback yet'), findsOneWidget);
    },
  );

  testWidgetsAtScreenshotMoment(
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

      expect(_itemsUnderWay(tester), 1);
      expect(openCounts, [1]);
    },
  );

  for (final (name, screen) in [
    ('iphone', EScreenFixture.ethansIphone),
    ('mac', EScreenFixture.macWindow(width: 1204, height: 1054)),
  ].drawnThisRun) {
    testWidgetsAtScreenshotMoment(
      'an urgent follow-up can stop what runs, when sent or after '
      '($name)',
      (tester) async {
        screen.apply(tester);
        final SampleCheckouts checkouts = (await tester.runAsync(
          SampleCheckouts.create,
        ))!;
        addTearDown(checkouts.delete);
        addTearDown(() => tester.pumpWidget(const SizedBox()));
        final followUps = <Map<String, dynamic>>[];
        final unsends = <String>[];
        final interrupts = <String>[];
        final navigatorKey = GlobalKey<NavigatorState>();
        final running = ReceivedFeedback(
          id: 'running-tests',
          app: 'books',
          message: 'Show reading time left on each book',
          sentAt: ago(const Duration(minutes: 12)),
          platform: 'iOS 430x932',
          status: FeedbackStatus.working,
          hasScreenshot: false,
          startedAt: ago(const Duration(minutes: 11)),
          canStop: true,
          canInterrupt: true,
          progress: FeedbackProgress(
            step: 'Run the Books tests',
            updatedAt: ago(const Duration(minutes: 2)),
          ),
          conversation: [
            FeedbackMessage(
              id: 'round-minutes',
              at: ago(const Duration(minutes: 1)),
              author: FeedbackAuthor.user,
              isUnread: true,
              text: 'Round it to whole minutes.',
            ),
            FeedbackMessage(
              id: 'wrong-screen',
              at: ago(const Duration(seconds: 20)),
              author: FeedbackAuthor.user,
              isUnread: true,
              text:
                  'Wrong screen. Put the time on the book page, not the shelf.',
            ),
          ],
        );
        final FeedbackService service = sampleFeedbackService(
          received: [running],
          onFollowUpSent: (request) =>
              followUps.add(jsonDecode(request.body) as Map<String, dynamic>),
          onInterruptPosted: (request) => interrupts.add(request.url.path),
          onFollowUpUnsent: (request) => unsends.add(request.url.path),
        );
        await tester.pumpWidget(
          EApp(
            displayName: 'Workbench',
            navigatorKey: navigatorKey,
            theme: ETheme.material3Dark,
            aroundRoutes: (routes) => SendFeedbackAnywhere(
              appName: 'Workbench',
              outbox: _InstantOutbox(service),
              navigatorKey: navigatorKey,
              routes: routes,
            ),
            home: FeedbackScreen(
              feed: ReceivedFeedbackFeed(service),
              trigger: sampleDeployTrigger(checkouts.projects),
              rememberedSyncApps: RememberedSyncApps(
                directory: () async => checkouts.flutterRoot,
              ),
            ),
          ),
        );

        /// For what moves or opens by itself.
        Future<void> settle() async {
          for (var frame = 0; frame < 5; frame++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
        }

        Future<void> untilShown(Finder awaited) => tester.pumpUntil(
          () => awaited.evaluate().isNotEmpty,
          what: '$awaited',
        );

        if (name == 'iphone') {
          await untilShown(find.text(running.message));
          await tester.tap(find.text(running.message));
        }
        await untilShown(find.text('Interrupt now'));
        await settle();
        await tester.ensureVisible(find.text('Interrupt now'));
        await settle();
        expect(
          find.textContaining('Run the Books tests (begun'),
          findsOneWidget,
        );
        await updateScreenshot(tester, 'unread-follow-up-$name');

        await tester.ensureVisible(find.text('Follow up'));
        await tester.tap(find.text('Follow up'));
        await settle();
        await tester.enterText(
          find.byType(TextField),
          'Stop, this is the wrong screen.',
        );
        await settle();
        await updateScreenshot(tester, 'urgent-follow-up-$name');
        expect(tester.takeException(), isNull);
        expect(find.text('Send after this step'), findsOneWidget);
        await tester.runAsync(() => tester.tap(find.text('Stop and send')));
        await tester.pumpUntil(
          () => find.byType(FollowUpComposer).evaluate().isEmpty,
          what: 'the composer closes',
        );
        await settle();
        expect(followUps.single['interrupt'], isTrue);
        expect(find.byType(FollowUpComposer), findsNothing);

        await tester.ensureVisible(find.text('Interrupt now'));
        await tester.runAsync(() => tester.tap(find.text('Interrupt now')));
        await untilShown(find.textContaining('Interrupting.'));
        await settle();
        expect(interrupts.single, '/feedback/running-tests/interrupt');
        expect(find.textContaining('Interrupting.'), findsOneWidget);
        expect(find.text('Interrupt now'), findsNothing);

        // Every unread message can be unsent, not only the one waited on.
        expect(find.text('Unsend'), findsNWidgets(2));
        await tester.ensureVisible(find.text('Unsend').first);
        await tester.runAsync(() => tester.tap(find.text('Unsend').first));
        await untilShown(find.text('Unsending'));
        expect(
          unsends.single,
          '/feedback/running-tests/follow-ups/round-minutes',
        );
        expect(find.text('Unsending'), findsOneWidget);
      },
    );
  }

  testWidgetsAtScreenshotMoment(
    'a server that stops answering keeps the queue and says so',
    (tester) async {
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
      expect(_itemsUnderWay(tester), 3);
      expect(find.text('Server not answering'), findsNothing);

      isReachable = false;
      await tester.pump(const Duration(seconds: 110));
      await tester.pump();
      expect(_itemsUnderWay(tester), 3);
      expect(find.text('Server not answering'), findsNothing);

      await tester.pump(const Duration(seconds: 20));
      await tester.pump();
      expect(_itemsUnderWay(tester), 3);
      expect(find.text('Server not answering'), findsOneWidget);
      expect(find.text('Reopen Workbench'), findsNothing);
      expectNothingElseCutOff(tester);
      await updateScreenshot(tester, 'feedback-server-not-answering-iphone');
    },
  );

  testWidgetsAtScreenshotMoment(
    'an open Workbench older than the server offers to reopen, and does not blame the server',
    (tester) async {
      final VersionSkewWatch real = VersionSkewWatch.ofThisApp;
      addTearDown(() => VersionSkewWatch.ofThisApp = real);
      VersionSkewWatch.ofThisApp = VersionSkewWatch(
        reader: WorkbenchProgram.macApp,
        ownVersion: () => WorkbenchVersion.tryParse('1798000000'),
      );
      var reopened = 0;
      var isNewerThanApp = false;
      await openFeedback(
        tester,
        screen: EScreenFixture.macWindow(width: 1440, height: 900),
        service: sampleFeedbackService(
          received: received,
          isNewerThanApp: () => isNewerThanApp,
        ),
        onReopenSelected: () => reopened++,
      );
      final State<StatefulWidget> list = tester.state(
        find.byType(Scrollable).first,
      );

      isNewerThanApp = true;
      await tester.pump(const Duration(minutes: 1));
      await tester.pump();
      expect(find.text("Can't read the server's answer"), findsOneWidget);
      expect(find.text('Server not answering'), findsNothing);
      expect(_itemsUnderWay(tester), 3);
      expect(tester.state(find.byType(Scrollable).first), same(list));
      expectNothingElseCutOff(tester);
      await updateScreenshot(tester, 'feedback-older-than-server-mac');
      await tester.tap(find.text('Reopen Workbench'));
      expect(reopened, 1);

      isNewerThanApp = false;
      await tester.pump(const Duration(seconds: 6));
      await tester.pump();
      expect(find.text("Can't read the server's answer"), findsNothing);
    },
  );
}
