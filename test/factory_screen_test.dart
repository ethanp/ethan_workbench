import 'dart:io';
import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy_queue.dart';
import 'package:workbench/deploy/deploy_run_record.dart';
import 'package:workbench/deploy/deploys_screen.dart';
import 'package:workbench/factory/factory_report.dart';
import 'package:workbench/factory/factory_screen.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/feedback/received_feedback_feed.dart';
import 'package:workbench/feedback/session_progress.dart';
import 'package:workbench/projects/workbench_project.dart';

import 'support/feedback_service_sample.dart';
import 'support/projects_screen_sample.dart';

/// The Factory tab on the phone and on the Mac.
void main() {
  setUpAll(ETheme.loadAssetsForWidgetTests);

  final now = DateTime(2026, 3, 4, 18, 45);
  DateTime ago(int minutes) => now.subtract(Duration(minutes: minutes));

  ReceivedFeedback item(
    String id,
    String app,
    String summary, {
    FeedbackStatus status = FeedbackStatus.working,
    int startedMinutesAgo = 10,
    DateTime? resolvedAt,
    DesignFirstStep? designFirstStep,
    FeedbackProgress? progress,

    /// Whether another item's session has it, so it takes no slot of its own.
    bool isShared = false,
  }) => ReceivedFeedback(
    id: '$id-0000-0000-0000',
    app: app,
    message: summary,
    summary: summary,
    sentAt: ago(startedMinutesAgo + 1),
    platform: 'iOS 430x932',
    status: status,
    hasScreenshot: false,
    startedAt: status == FeedbackStatus.waiting ? null : ago(startedMinutesAgo),
    resolvedAt: resolvedAt,
    designFirstStep: designFirstStep,
    progress: progress,
    sharedSession: isShared
        ? const SharedFeedbackSession(feedbackId: 'ship0001', isUnread: false)
        : null,
  );

  FeedbackProgress progress({
    DateTime? landedAt,
    int done = 2,
    int steps = 5,
    String step = 'Reading',
    int stepMinutesAgo = 0,
  }) => FeedbackProgress(
    step: step,
    updatedAt: now,
    stepStartedAt: ago(stepMinutesAgo),
    landedAt: landedAt,
    plan: [
      for (var index = 0; index < steps; index++)
        PlanStep(title: 'Step $index', doneAt: index < done ? now : null),
    ],
  );

  /// Four changes resolved earlier today, each 25 minutes from start to
  /// installed.
  final List<ReceivedFeedback> resolved = [
    for (final (index, app) in [
      'workouts',
      'books',
      'finances',
      'health',
    ].indexed)
      item(
        'done000$index',
        app,
        'Done',
        status: FeedbackStatus.resolved,
        startedMinutesAgo: 100 + index * 30,
        resolvedAt: ago(75 + index * 30),
      ),
  ];

  final List<ReceivedFeedback> inFlight = [
    item(
      'wait0001',
      'workouts',
      'Watch haptics for a free session',
      status: FeedbackStatus.waiting,
    ),
    item('ship0001', 'workouts', 'Rest timer under sets'),
    item('ship0002', 'workouts', 'Hang grip log', isShared: true),
    item(
      'test0001',
      'finances',
      'FIRE age chart',
      startedMinutesAgo: 31,
      progress: progress(
        step: 'Running the finances chart tests',
        stepMinutesAgo: 4,
      ),
    ),
    item(
      'pick0001',
      'workbench',
      'Factory pipeline',
      status: FeedbackStatus.review,
      designFirstStep: DesignFirstStep.pick,
    ),
    item(
      'work0001',
      'workbench',
      'Deploy log search',
      startedMinutesAgo: 11,
      progress: progress(step: 'Reading deploys_screen.dart'),
    ),
    item(
      'land0001',
      'health',
      'Symptom filter',
      progress: progress(landedAt: ago(2)),
      isShared: true,
    ),
    item(
      'work0002',
      'books',
      'Series grouping',
      startedMinutesAgo: 22,
      progress: progress(
        done: 1,
        steps: 6,
        step: 'Editing series_shelf.dart',
        stepMinutesAgo: 2,
      ),
    ),
  ];

  FactoryReport reportWith(List<TestRun> testRuns) => FactoryReport(
    isPaused: false,
    holdReason: null,
    warnings: const [],
    load: 14.6,
    freeDiskGB: 79,
    gpuPercent: 7,
    gpuApps: const [],
    owners: const [
      FactoryOwner(
        id: 'Feedback 1f2e3d4c',
        name: 'Feedback 1f2e3d4c',
        isStoppable: true,
        processCount: 14,
        cpuPercent: 212,
        memoryMB: 1840,
      ),
      FactoryOwner(
        id: 'service:daemon',
        name: 'Workbench daemon',
        isStoppable: false,
        processCount: 6,
        cpuPercent: 20,
        memoryMB: 448,
      ),
    ],
    bootedSimulators: const [],
    usualTrain: const Duration(minutes: 3),
    trainStartedAt: ago(4),
    trainRiders: [
      TrainRider(
        feedbackIds: const ['ship0001'],
        queuedAt: ago(5),
        isOnTrain: true,
      ),
      TrainRider(feedbackIds: const ['ship0002'], queuedAt: ago(1)),
    ],
    testRuns: testRuns,
  );

  const testingFireChart = TestRun(
    feedbackIds: ['test0001'],
    isWaiting: false,
  );

  final List<WorkbenchProject> projects = [
    for (final app in ['books', 'finances', 'health', 'workbench', 'workouts'])
      WorkbenchProject(
        projectId: app,
        name: app,
        path: '/code/Flutter/$app',
        platforms: const {DeployPlatform.ios},
        iconPngBytes: _iconOf(app),
      ),
  ];

  final List<DeployRunRecord> history = [
    for (final project in projects)
      DeployRunRecord(
        runId: 'run-${project.projectId}',
        projectId: project.projectId,
        projectName: project.name,
        platform: DeployPlatform.ios,
        force: false,
        status: DeployJobStatus.succeeded,
        startedAt: ago(600),
        finishedAt: ago(596),
      ),
  ];

  final queue = DeployQueue(
    active: [
      DeployJob(
        jobId: 'job-health',
        projectId: 'health',
        projectName: 'health',
        platform: DeployPlatform.ios,
        force: false,
        status: DeployJobStatus.running,
        log: '',
        createdAt: ago(1),
        startedAt: ago(1),
      ),
    ],
  );

  Future<List<String?>> openFactory(
    WidgetTester tester, {
    required EScreenFixture screen,
    List<ReceivedFeedback>? feedback,
    bool Function()? isReachable,
    List<DeployRunRecord>? deployHistory,
    DeployQueue? deployQueue,
    ValueChanged<ETabBadge>? onTabBadgeChanged,
    List<TestRun> testRuns = const [testingFireChart],
  }) async {
    screen.apply(tester);
    final stoppedOwnerIds = <String?>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: ETheme.material3Dark,
        debugShowCheckedModeBanner: false,
        home: FactoryScreen(
          trigger: sampleDeployTrigger(
            projects,
            factoryReport: reportWith(testRuns),
            deployHistory: deployHistory ?? history,
            deployQueue: deployQueue ?? queue,
            stoppedOwnerIds: stoppedOwnerIds,
          ),
          feed: ReceivedFeedbackFeed(
            sampleFeedbackService(
              received: feedback ?? [...resolved, ...inFlight],
              isReachable: isReachable,
            ),
          ),
          onTabBadgeChanged: onTabBadgeChanged,
          clock: () => now,
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
    // Icons decode, and their name tints are sampled, off the test's clock.
    for (final image in tester.widgetList<Image>(find.byType(Image))) {
      await tester.runAsync(
        () => precacheImage(
          image.image,
          tester.element(find.byType(Navigator).first),
        ),
      );
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    return stoppedOwnerIds;
  }

  for (final (screen, screenshot) in [
    (EScreenFixture.ethansIphone, 'factory_phone'),
    (EScreenFixture.macWindow(width: 1066, height: 1021), 'factory_mac'),
  ]) {
    testWidgets('${screen.name} fits the pipeline', (tester) async {
      await openFactory(tester, screen: screen);
      expect(tester.takeException(), isNull);
      if (!autoUpdateGoldenFiles) return;
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../screenshots/$screenshot.png'),
      );
    });
  }

  testWidgets('an item sent since the last report is soon under Waiting', (
    tester,
  ) async {
    final onServer = <ReceivedFeedback>[];
    await openFactory(
      tester,
      screen: EScreenFixture.macWindow(width: 1066, height: 1021),
      feedback: onServer,
    );
    final waiting = inFlight.firstWhere(
      (item) => item.status == FeedbackStatus.waiting,
    );
    final String title = waiting.summary ?? waiting.message;
    expect(find.text(title), findsNothing);

    onServer.add(waiting);
    // The Feedback tab's own interval, far short of the next report.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    expect(find.text(title), findsOneWidget);
  });

  testWidgets('a change at work says what Claude is doing and for how long', (
    tester,
  ) async {
    for (final screen in [
      EScreenFixture.ethansIphone,
      EScreenFixture.macWindow(width: 1066, height: 1021),
    ]) {
      await openFactory(tester, screen: screen);

      for (final (step, duration) in [
        ('Running the finances chart tests', 'for 4m'),
        ('Editing series_shelf.dart', 'for 2m'),
        ('Reading deploys_screen.dart', 'for <1m'),
      ]) {
        expect(find.text(step), findsOneWidget, reason: screen.name);
        expect(find.text(duration), findsOneWidget, reason: screen.name);
      }
      expect(
        find.textContaining('11m'),
        findsNothing,
        reason: 'when an item started is not shown, ${screen.name}',
      );
      // The next screen starts its own polls.
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('each change stands in the column of its stage', (tester) async {
    await openFactory(
      tester,
      screen: EScreenFixture.macWindow(width: 1066, height: 1021),
    );

    for (final (title, stage) in [
      ('Watch haptics for a free session', 'Waiting'),
      ('Deploy log search', 'Working'),
      ('Factory pipeline', 'Working'),
      ('FIRE age chart', 'Testing'),
      ('Rest timer under sets', 'Merging'),
      ('Symptom filter', 'Deploying'),
    ]) {
      expect(
        tester.getTopLeft(find.text(title)).dx,
        closeTo(tester.getTopLeft(find.text(stage)).dx, 12),
        reason: '$title is $stage',
      );
    }
    expect(find.textContaining('Merging is the chokepoint'), findsOneWidget);
    expect(find.text('1 on the train · 1 next\nusual 3m'), findsOneWidget);
    expect(find.text('on the train · 4m'), findsOneWidget);
    expect(find.text('next train · 1m'), findsOneWidget);
    expect(find.textContaining('4 of 4 sessions'), findsOneWidget);
    expect(find.text('your pick of 5 designs'), findsOneWidget);
    expect(find.textContaining('All but what needs you'), findsOneWidget);
    expect(find.text('iPhone · now · ~3m'), findsOneWidget);
  });

  testWidgets('Testing counts the slots taken, and says which change waits '
      'for one', (tester) async {
    await openFactory(
      tester,
      screen: EScreenFixture.macWindow(width: 1066, height: 1021),
      testRuns: const [
        testingFireChart,
        // A session you started holds the other slot.
        TestRun(feedbackIds: [], isWaiting: false),
        TestRun(feedbackIds: ['work0001'], isWaiting: true),
      ],
    );

    expect(find.text('2 of 2 slots · 1 waiting'), findsOneWidget);
    expect(find.textContaining('waiting for a test slot'), findsOneWidget);
    expect(find.textContaining('running tests'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Deploy log search')).dx,
      closeTo(tester.getTopLeft(find.text('Testing')).dx, 12),
    );
  });

  testWidgets('the phone says which change waits for a test slot', (
    tester,
  ) async {
    await openFactory(
      tester,
      screen: EScreenFixture.ethansIphone,
      testRuns: const [
        TestRun(feedbackIds: ['work0001'], isWaiting: true),
      ],
    );

    expect(find.text('waits for a slot'), findsOneWidget);
  });

  testWidgets('on the phone each change sits under its stage on one line, and '
      'the chokepoint names itself', (tester) async {
    await openFactory(tester, screen: EScreenFixture.ethansIphone);
    double top(String text) => tester.getTopLeft(find.text(text)).dy;

    final List<String> downTheLine = [
      'Waiting',
      'Watch haptics for a free session',
      'Working',
      'Series grouping',
      'Factory pipeline',
      'Deploy log search',
      'Testing',
      'FIRE age chart',
      'Merging',
      'On the train · 4m, usual 3m',
      'Rest timer under sets',
      'Next train',
      'Hang grip log',
      'Deploying',
      'Symptom filter',
    ];
    expect(
      downTheLine.map(top),
      orderedEquals(downTheLine.map(top).toList()..sort()),
    );
    expect(find.text('Merging is backed up'), findsOneWidget);
    expect(find.textContaining('Everything else moves.'), findsOneWidget);
    expect(find.text('train is slow'), findsOneWidget);
    expect(find.text('running long'), findsOneWidget);
    expect(find.text('your pick'), findsOneWidget);
    expect(find.text('iPhone, ~3m'), findsOneWidget);
    expect(find.text('Pause'), findsNothing);
  });

  testWidgets(
    'the tab counts the deploys in the queue, and failed ones first',
    (tester) async {
      final badges = <ETabBadge>[];
      await openFactory(
        tester,
        screen: EScreenFixture.ethansIphone,
        onTabBadgeChanged: badges.add,
      );
      expect(badges.last.count, 1);
      expect(badges.last.meaning, ETabBadgeMeaning.inProgress);
      await tester.pumpWidget(const SizedBox());

      badges.clear();
      await openFactory(
        tester,
        screen: EScreenFixture.ethansIphone,
        onTabBadgeChanged: badges.add,
        deployHistory: [
          DeployRunRecord(
            runId: 'run-failed',
            projectId: 'books',
            projectName: 'books',
            platform: DeployPlatform.ios,
            force: false,
            status: DeployJobStatus.failed,
            startedAt: ago(3),
            finishedAt: ago(2),
          ),
        ],
      );
      expect(badges.last.count, 1);
      expect(badges.last.meaning, ETabBadgeMeaning.needsAttention);
      expect(find.text('1 deploy failed ›'), findsOneWidget);
    },
  );

  for (final (screen, size) in [
    (EScreenFixture.ethansIphone, 'phone'),
    (EScreenFixture.macWindow(width: 1066, height: 1021), 'Mac'),
  ]) {
    testWidgets('the deploy queue and past deploys open from the $size', (
      tester,
    ) async {
      await openFactory(tester, screen: screen);
      await tester.tap(find.text('Deploys ›'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(DeploysScreen), findsOneWidget);
    });
  }

  testWidgets('deploys are listed in queue order, and a lone stage does not '
      'claim the others move', (tester) async {
    DeployJob job(String app, DeployJobStatus status) => DeployJob(
      jobId: 'job-$app',
      projectId: app,
      projectName: app,
      platform: DeployPlatform.ios,
      force: false,
      status: status,
      log: '',
      createdAt: ago(1),
      startedAt: status == DeployJobStatus.running ? ago(1) : null,
    );
    await openFactory(
      tester,
      screen: EScreenFixture.ethansIphone,
      feedback: const [],
      deployQueue: DeployQueue(
        active: [job('health', DeployJobStatus.running)],
        waiting: [job('books', DeployJobStatus.queued)],
      ),
    );
    expect(
      tester.getTopLeft(find.text('Deploy health')).dy,
      lessThan(tester.getTopLeft(find.text('Deploy books')).dy),
    );
    expect(find.text('Deploying is backed up'), findsOneWidget);
    expect(find.textContaining('Everything else moves'), findsNothing);
  });

  testWidgets('a change running over its usual time moves the estimate and '
      'keeps the first one', (tester) async {
    await openFactory(
      tester,
      screen: EScreenFixture.macWindow(width: 1066, height: 1021),
    );

    // Started 31 minutes ago with a usual 25, so it was due at 6:39; it still
    // has a train (3m) and a deploy (4m) to go.
    expect(find.text('6:52'), findsWidgets);
    expect(find.text('was 6:39'), findsOneWidget);
  });

  testWidgets('an unreadable feedback service is said, with deploys still '
      'shown', (tester) async {
    await openFactory(
      tester,
      screen: EScreenFixture.ethansIphone,
      isReachable: () => false,
    );

    expect(find.textContaining('Feedback is missing'), findsOneWidget);
    expect(find.text('Deploy health'), findsOneWidget);
  });

  testWidgets('nothing in flight says so', (tester) async {
    EScreenFixture.ethansIphone.apply(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: ETheme.material3Dark,
        home: FactoryScreen(
          trigger: sampleDeployTrigger(const []),
          feed: ReceivedFeedbackFeed(sampleFeedbackService()),
          clock: () => now,
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
    addTearDown(() => tester.pumpWidget(const SizedBox()));

    expect(find.text('Nothing is in flight'), findsOneWidget);
  });

  testWidgets('one owner is stopped only once confirmed, and the daemon '
      'offers no stop', (tester) async {
    final List<String?> stoppedOwnerIds = await openFactory(
      tester,
      screen: EScreenFixture.ethansIphone,
    );
    await tester.tap(find.byTooltip('Factory controls'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Processes ›'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextButton, 'Stop'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Stop'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(stoppedOwnerIds, isEmpty);

    await tester.tap(find.widgetWithText(TextButton, 'Stop'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Stop').last);
    await tester.pumpAndSettle();
    expect(stoppedOwnerIds, ['Feedback 1f2e3d4c']);
  });
}

Uint8List? _iconOf(String app) {
  final file = File('test/support/app_icons/$app.png');
  return file.existsSync() ? file.readAsBytesSync() : null;
}
