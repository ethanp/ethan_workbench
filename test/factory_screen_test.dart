import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/agents/agent_work.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy_queue.dart';
import 'package:workbench/deploy/deploy_run_record.dart';
import 'package:workbench/deploy/deploys_screen.dart';
import 'package:workbench/factory/factory_change_cards.dart';
import 'package:workbench/factory/factory_report.dart';
import 'package:workbench/factory/release_train.dart';
import 'package:workbench/factory/factory_screen.dart';
import 'package:workbench/projects/project_app_icon_tile.dart';
import 'package:workbench/factory/factory_utilization_chart.dart';
import 'package:workbench/factory/factory_vital_chart.dart';
import 'package:workbench/power/mac_power_reading.dart';
import 'package:workbench/factory/factory_timeline.dart';
import 'package:workbench/factory/factory_timeline_record.dart';
import 'package:workbench/feedback/feedback_status.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/finishing/shipped_change.dart';
import 'package:workbench/feedback/received_feedback_feed.dart';
import 'package:workbench/feedback/session_progress.dart';
import 'package:workbench/projects/workbench_project.dart';

import 'support/feedback_service_sample.dart';
import 'support/projects_screen_sample.dart';

import 'package:workbench/feedback/design_first_step.dart';
import 'package:workbench/feedback/feedback_changes.dart';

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

    /// Whether another item's session has it, so it takes no bay of its own.
    bool isShared = false,

    /// Its session ended: the factory has it.
    DateTime? shippedAt,
    bool isShipmentLanded = false,
    List<UnqueuedDeploy> notQueued = const [],

    /// Its turn for a session.
    int? queuePosition,

    /// The id of the item it is worked as one with.
    String? joinedTo,

    /// The lines its code adds and removes.
    (int, int)? changedLines,
  }) => ReceivedFeedback(
    changeCounts: changedLines == null
        ? null
        : FeedbackChangeCounts(
            commitCount: 1,
            repoCount: 1,
            added: changedLines.$1,
            removed: changedLines.$2,
          ),
    joint: joinedTo == null
        ? null
        : JointWorkLink(withId: joinedTo, at: ago(5)),
    shippedAt: shippedAt,
    queuePosition: queuePosition,
    landed: isShipmentLanded ? LandedShipment(notQueued: notQueued) : null,
    baySession:
        shippedAt != null ||
            joinedTo != null ||
            status != FeedbackStatus.working
        ? null
        : isShared
        ? 'bay-work0001'
        : 'bay-$id',
    // Items that share a session share its bay.
    workedInSession: isShared || id == 'work0001' ? 'aaaa1111' : null,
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
        ? const SharedFeedbackSession(feedbackId: 'work0001', isUnread: false)
        : null,
  );

  FeedbackProgress progress({
    DateTime? landedAt,
    int done = 2,
    int steps = 5,
    String step = 'Reading',
    int stepMinutesAgo = 0,
    List<ActivitySpan> spans = const [],
  }) => FeedbackProgress(
    spans: spans,
    step: step,
    updatedAt: now,
    stepStartedAt: ago(stepMinutesAgo),
    landedAt: landedAt,
    plan: [
      for (var index = 0; index < steps; index++)
        PlanStep(title: 'Step $index', doneAt: index < done ? now : null),
    ],
  );

  /// Changes resolved earlier today, each 25 minutes from start to installed:
  /// its app, its name and how long ago it began.
  final List<ReceivedFeedback> resolved = [
    for (final (index, (app, title, startedMinutesAgo)) in const [
      ('workouts', 'Watch rest haptics', 100),
      ('books', 'Shelf by series', 130),
      ('finances', 'FIRE age on the header', 160),
      ('health', 'Trend line for sleep', 190),
      ('workbench', 'Deploy log filter', 112),
      ('workouts', 'Hang grip in the log', 68),
      ('books', 'Sort by last read', 190),
      ('finances', 'Rule from a payee', 66),
      ('health', 'Note tags', 140),
    ].indexed)
      item(
        'done000$index',
        app,
        title,
        status: FeedbackStatus.resolved,
        startedMinutesAgo: startedMinutesAgo,
        shippedAt: ago(startedMinutesAgo - 18),
        resolvedAt: ago(startedMinutesAgo - 25),
        progress: FeedbackProgress(
          step: 'Shipping',
          updatedAt: ago(startedMinutesAgo - 25),
          landedAt: ago(startedMinutesAgo - 20),
          spans: [
            ActivitySpan(
              activity: SessionActivity.testing,
              startedAt: ago(startedMinutesAgo - 11),
            ),
            ActivitySpan(
              activity: SessionActivity.running,
              startedAt: ago(startedMinutesAgo - 15),
            ),
            ActivitySpan(
              activity: SessionActivity.shipping,
              startedAt: ago(startedMinutesAgo - 16),
            ),
          ],
        ),
      ),
  ];

  final List<ReceivedFeedback> inFlight = [
    item(
      'wait0001',
      'workouts',
      'Watch haptics for a free session',
      status: FeedbackStatus.waiting,
      queuePosition: 0,
    ),
    item(
      'ship0001',
      'workouts',
      'Rest timer under sets',
      changedLines: (212, 90),
      startedMinutesAgo: 55,
      shippedAt: ago(40),
    ),
    item(
      'ship0002',
      'workouts',
      'Hang grip log',
      startedMinutesAgo: 50,
      shippedAt: ago(35),
    ),
    item(
      'work0003',
      'workbench',
      'Deploy filter chips',
      startedMinutesAgo: 9,
      isShared: true,
    ),
    item(
      'test0001',
      'finances',
      'FIRE age chart',
      changedLines: (143, 7),
      startedMinutesAgo: 31,
      progress: progress(
        step: 'Running the finances chart tests',
        stepMinutesAgo: 4,
        spans: [
          ActivitySpan(activity: SessionActivity.testing, startedAt: ago(8)),
        ],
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
      startedMinutesAgo: 80,
      shippedAt: ago(60),
      isShipmentLanded: true,
    ),
    item(
      'work0002',
      'books',
      'Series grouping',
      changedLines: (84, 31),
      startedMinutesAgo: 22,
      progress: progress(
        done: 1,
        steps: 6,
        step: 'Editing series_shelf.dart',
        stepMinutesAgo: 2,
      ),
    ),
  ];

  FactoryReport reportWith(
    List<TestRun> testRuns, {
    Duration? usualRunningTrain,
    TrainProgress? trainProgress,
    bool isTrainRunning = true,
  }) => FactoryReport(
    feedbackSessionLimit: 4,
    isPaused: false,
    holdReason: null,
    warnings: const [],
    load: 14.6,
    vitalsHistory: [
      // Quiet, a spike past 300%, and 20 minutes asleep before now.
      for (var minute = 179; minute >= 0; minute--)
        if (minute < 50 || minute > 70)
          MachineReading(
            at: ago(minute),
            load: minute == 0
                ? 14.6
                : minute == 118
                ? 27
                : 4 +
                      (minute % 60 - 30).abs() * 0.45 +
                      Random(minute).nextDouble() * 6,
            memoryUsedGB: 11.2 + sin(minute / 23) * 1.3,
            swapUsedGB: 0.7 + sin(minute / 31) * 0.2,
            freeDiskGB: 79 + minute / 40,
            chipWatts: 11.4 + sin(minute / 17) * 4,
            thermalPressure: minute > 110 && minute < 125
                ? ThermalPressure.moderate
                : ThermalPressure.nominal,
          ),
    ],
    memoryTotalGB: 16,
    swapTotalGB: 2,
    diskTotalGB: 460,
    power: const MacPowerReading(
      packageWatts: 11.4,
      thermalPressure: ThermalPressure.nominal,
    ),
    coreCount: 8,
    freeDiskGB: 79,
    gpuPercent: 7,
    gpuApps: const [],
    owners: const [
      FactoryOwner(
        id: 'session:1f2e3d4c',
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
    bootedSimulators: const ['meSim'],
    releaseTrain: ReleaseTrain(
      usual: const Duration(minutes: 3),
      usualRunning: usualRunningTrain,
      progress: trainProgress,
      startedAt: isTrainRunning ? ago(4) : null,
      riders: [
        TrainRider(
          feedbackIds: const ['ship0001'],
          queuedAt: ago(5),
          isOnTrain: true,
        ),
        TrainRider(feedbackIds: const ['ship0002'], queuedAt: ago(1)),
      ],
    ),
    testRuns: testRuns,
  );

  const testingFireChart = TestRun(feedbackIds: ['test0001'], isWaiting: false);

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

  SessionRun sessionRun(
    int bay,
    List<String> idStarts, {
    required int from,
    int? to,
    List<(int, int)> tested = const [],
  }) => SessionRun(
    bay: bay,
    itemIds: [for (final idStart in idStarts) '$idStart-0000-0000-0000'],
    startedAt: ago(from),
    endedAt: to == null ? null : ago(to),
    testRuns: [
      for (final (testedFrom, testedTo) in tested)
        TimelineSpan(from: ago(testedFrom), to: ago(testedTo)),
    ],
  );

  TrainRun trainRun(
    List<String> idStarts, {
    required int from,
    int? to,
    List<String> deployJobIds = const [],
  }) => TrainRun(
    deployJobIds: deployJobIds,
    startedAt: ago(from),
    endedAt: to == null ? null : ago(to),
    itemIdStarts: idStarts,
    testRuns: [TimelineSpan(from: ago(from - 1), to: ago((to ?? 0) + 2))],
  );

  final pastDay = FactoryTimelineRecord(
    sessions: [
      sessionRun(0, ['ship0001'], from: 170, to: 120, tested: [(140, 128)]),
      sessionRun(1, ['ship0002'], from: 150, to: 70, tested: [(130, 118)]),
      sessionRun(0, ['work0001'], from: 55, tested: [(30, 22), (12, 8)]),
      sessionRun(1, ['test0001'], from: 35, tested: [(9, 3)]),
    ],
    trains: [
      trainRun(['ship0001'], from: 116, to: 100),
      trainRun(['ship0002'], from: 66, to: 48),
      trainRun(['ship0001', 'ship0002'], from: 14),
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
    Duration? usualRunningTrain,
    TrainProgress? trainProgress,
    FactoryTimelineRecord? timeline,
    ValueChanged<String>? onFeedbackSelected,
    List<AgentWork> agents = const [],
    bool isTrainRunning = true,
  }) async {
    screen.apply(tester);
    final stoppedOwnerIds = <String?>[];
    // The chart's app colors are read from the icons in real time, ahead of the
    // frames that show them.
    await tester.runAsync(
      () => Future.wait([
        for (final project in projects)
          if (project.iconPngBytes case final bytes?)
            ProjectAppIconTile.titleColor(bytes),
      ]),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ETheme.material3Dark,
        debugShowCheckedModeBanner: false,
        home: FactoryScreen(
          onFeedbackSelected: onFeedbackSelected ?? (_) {},
          trigger: sampleDeployTrigger(
            projects,
            factoryReport: reportWith(
              testRuns,
              usualRunningTrain: usualRunningTrain,
              trainProgress: trainProgress,
              isTrainRunning: isTrainRunning,
            ),
            deployHistory: deployHistory ?? history,
            deployQueue: deployQueue ?? queue,
            stoppedOwnerIds: stoppedOwnerIds,
            factoryTimeline: timeline ?? pastDay,
            openAgents: OpenAgents(agents: agents),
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
    (EScreenFixture.macWindow(width: 1384, height: 1221), 'factory_mac'),
  ]) {
    testWidgetsAtScreenshotMoment('${screen.name} fits the pipeline', (
      tester,
    ) async {
      await openFactory(tester, screen: screen);
      expect(tester.takeException(), isNull);
      // Three of four bays are at work and a train runs, so none takes more.
      expect(
        find.textContaining(RegExp('Bay 4 (· )?held for the release train')),
        findsOneWidget,
      );
      if (!autoUpdateGoldenFiles) return;
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../screenshots/$screenshot.png'),
      );
    });
  }

  TrainTest trainTest(String name, TrainTestState state, {int runs = 20}) =>
      TrainTest(
        file: 'test/${name}_test.dart',
        state: state,
        startedAt: state == TrainTestState.waiting ? null : ago(1),
        seconds: state.isOver ? 6 : null,
        range: runs < 5 ? null : const SecondsRange(4, 9),
        runs: runs,
      );

  final trainProgress = TrainProgress(
    left: const SecondsRange(95, 190),
    steps: [
      const TrainStep(
        kind: 'analyze',
        folder: 'Flutter/workouts',
        state: TrainTestState.passed,
        tests: [
          TrainTest(file: 'flutter analyze', state: TrainTestState.passed),
        ],
      ),
      TrainStep(
        kind: 'test',
        folder: 'Flutter/workouts',
        state: TrainTestState.running,
        left: const SecondsRange(95, 190),
        tests: [
          for (var index = 0; index < 17; index++)
            trainTest('set_log_$index', TrainTestState.passed),
          trainTest('rest_timer', TrainTestState.failed),
          trainTest('shelf_sync', TrainTestState.rerunning),
          trainTest('deploy_mirror', TrainTestState.flaky),
          trainTest('hang_grip', TrainTestState.running),
          trainTest('watch_haptics', TrainTestState.running),
          for (var index = 0; index < 27; index++)
            trainTest('template_$index', TrainTestState.waiting),
          trainTest('plate_math', TrainTestState.waiting, runs: 2),
        ],
      ),
    ],
  );

  for (final (screen, size) in [
    (EScreenFixture.ethansIphone, 'phone'),
    (EScreenFixture.macWindow(width: 1384, height: 1221), 'mac'),
  ]) {
    testWidgetsAtScreenshotMoment(
      'the release train shows its checks on the $size',
      (tester) async {
        await openFactory(tester, screen: screen, trainProgress: trainProgress);
        expect(tester.takeException(), isNull);
        expect(find.textContaining('lands in 1m 35s–3m 10s'), findsWidgets);
        final String? renderDir = Platform.environment['RENDER_DIR'];
        final bool isRendering = renderDir != null && autoUpdateGoldenFiles;
        if (isRendering) {
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('$renderDir/train_$size.png'),
          );
        }
        if (size != 'phone') return;
        await tester.ensureVisible(find.text('Release train'));
        await tester.pump();
        await tester.tap(find.text('Release train'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('rerunning alone'), findsOneWidget);
        expect(find.text('passed alone'), findsOneWidget);
        if (isRendering) {
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('$renderDir/train_screen_phone.png'),
          );
        }
      },
    );
  }

  testWidgetsAtScreenshotMoment(
    'an item sent since the last report is soon under Waiting',
    (tester) async {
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
    },
  );

  testWidgetsAtScreenshotMoment(
    'a change at work says what Claude is doing and for how long',
    (tester) async {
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
        // The next screen starts its own polls.
        await tester.pumpWidget(const SizedBox());
      }
    },
  );

  /// One change long on one action, and one not quite.
  final List<ReceivedFeedback> longOnOneAction = [
    ...resolved,
    item(
      'slow0001',
      'books',
      'Series grouping',
      startedMinutesAgo: 24,
      progress: progress(step: 'Editing series_shelf.dart', stepMinutesAgo: 16),
    ),
    item(
      'fine0001',
      'finances',
      'FIRE age chart',
      startedMinutesAgo: 20,
      progress: progress(
        step: 'Running the finances chart tests',
        stepMinutesAgo: 15,
      ),
    ),
  ];

  for (final (screen, size) in [
    (EScreenFixture.ethansIphone, 'phone'),
    (EScreenFixture.macWindow(width: 1066, height: 1021), 'Mac'),
  ]) {
    testWidgetsAtScreenshotMoment(
      'a session over 15 minutes on one action is highlighted on '
      'the $size',
      (tester) async {
        await openFactory(
          tester,
          screen: screen,
          feedback: longOnOneAction,
          deployQueue: const DeployQueue(),
          testRuns: const [],
        );
        expect(tester.takeException(), isNull);
        final String? renderDir = Platform.environment['RENDER_DIR'];
        if (renderDir != null && autoUpdateGoldenFiles) {
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('$renderDir/long_action_$size.png'),
          );
        }
        Color? colorOf(String text) =>
            tester.widget<Text>(find.text(text)).style?.color;

        for (final text in ['Editing series_shelf.dart', 'for 16m']) {
          expect(colorOf(text), EColors.warning, reason: text);
        }
        // 15 minutes is not over it.
        for (final text in ['Running the finances chart tests', 'for 15m']) {
          expect(colorOf(text), isNot(EColors.warning), reason: text);
        }
      },
    );
  }

  for (final (screen, size) in [
    (EScreenFixture.ethansIphone, 'phone'),
    (EScreenFixture.macWindow(width: 1384, height: 1221), 'mac'),
  ]) {
    testWidgetsAtScreenshotMoment(
      'the vitals strip reads the Mac and charts the one selected on the $size',
      (tester) async {
        await openFactory(tester, screen: screen);
        for (final reading in [
          '183%',
          '4.8 GB',
          '11.2 of 16 used',
          '0.7 GB',
          '79 GB',
          'of 460 GB',
          '11.4 W',
          'Cool',
        ]) {
          expect(find.text(reading), findsOneWidget, reason: reading);
        }
        expect(find.byType(FactoryUtilizationChart), findsNothing);
        expect(find.byType(FactoryVitalChart), findsNothing);

        final String? renderDir = Platform.environment['RENDER_DIR'];
        Future<void> capture(String name) async {
          if (renderDir == null || !autoUpdateGoldenFiles) return;
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('$renderDir/${name}_$size.png'),
          );
        }

        await capture('strip');
        await tester.tap(find.text('Processor'));
        await tester.pumpAndSettle();
        expect(find.byType(FactoryUtilizationChart), findsOneWidget);
        await capture('processor');
        for (final vital in [
          'Memory free',
          'Swap',
          'Disk free',
          'Chip power',
          'Heat',
        ]) {
          await tester.tap(find.text(vital));
          await tester.pumpAndSettle();
          expect(find.byType(FactoryVitalChart), findsOneWidget, reason: vital);
          expect(find.byType(FactoryUtilizationChart), findsNothing);
          await capture(vital.split(' ').first.toLowerCase());
        }
        await tester.tap(find.byTooltip('Close history'));
        await tester.pumpAndSettle();
        expect(find.byType(FactoryVitalChart), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgetsAtScreenshotMoment(
    'sessions stand in their bays over the belt the factory works',
    (tester) async {
      await openFactory(
        tester,
        screen: EScreenFixture.macWindow(width: 1066, height: 1021),
      );
      Offset at(String text) => tester.getTopLeft(find.text(text).first);

      // The bays fill in the order their sessions began, left to right.
      final List<String> bays = [
        'FIRE age chart',
        'Series grouping',
        'Deploy log search',
        'Bay 4 · held for the release train',
      ];
      expect(
        bays.map((title) => at(title).dx),
        orderedEquals(bays.map((title) => at(title).dx).toList()..sort()),
      );
      expect(find.text('+ Deploy filter chips'), findsOneWidget);
      expect(find.text('Step 3 of 5 · Step 2'), findsWidgets);
      // The held bay takes nothing, so the next in line waits below the bays.
      expect(
        at('Watch haptics for a free session').dy,
        greaterThan(at('Bay 4 · held for the release train').dy),
      );

      final List<String> belt = [
        'Hang grip log',
        'Rest timer under sets',
        'Symptom filter',
      ];
      expect(
        belt.map((title) => at(title).dx),
        orderedEquals(belt.map((title) => at(title).dx).toList()..sort()),
      );
      for (final title in belt) {
        expect(at(title).dy, greaterThan(at('FIRE age chart').dy));
      }
      expect(
        at('Waits for you · Factory pipeline').dy,
        lessThan(at('Bay 1').dy),
      );
      expect(find.text('your pick of 5 designs'), findsOneWidget);
      expect(
        find.text('Sessions · 3 of 4 bays · 1 of 2 test slots'),
        findsOneWidget,
      );
      expect(
        find.text('Factory · lands and installs, no session'),
        findsOneWidget,
      );
      expect(
        find.text('Merging: 1 stopped · one train at a time'),
        findsOneWidget,
      );
      // Shipped changes hold no bay of their own, but the train they ride keeps
      // the fourth from what waits.
      expect(
        find.text(
          'Waiting: 1 stopped · the free bay is held for the release train',
        ),
        findsOneWidget,
      );
      expect(find.text('Next train · waits for this one'), findsOneWidget);
      expect(find.text('On the train · 4m, usual 3m'), findsOneWidget);
      expect(
        find.text('✓ landed\niPhone · now · ~3m\nthen: refresh, resolve'),
        findsOneWidget,
      );
      expect(find.text('183%'), findsOneWidget);
    },
  );

  for (final (screen, size) in [
    (EScreenFixture.ethansIphone, 'phone'),
    (EScreenFixture.macWindow(width: 1066, height: 1021), 'Mac'),
  ]) {
    testWidgetsAtScreenshotMoment(
      'pressing a change on the $size asks for its item\'s page',
      (tester) async {
        final opened = <String>[];
        await openFactory(
          tester,
          screen: screen,
          onFeedbackSelected: opened.add,
        );
        for (final text in [
          'Series grouping',
          '+ Deploy filter chips',
          'Hang grip log',
          'Symptom filter',
          'your pick of 5 designs',
        ]) {
          // The bays' history below says some names again.
          await tester.ensureVisible(find.text(text).first);
          await tester.pump();
          await tester.tap(find.text(text).first);
          await tester.pump();
        }
        expect(opened, [
          for (final idStart in [
            'work0002',
            'work0003',
            'ship0002',
            'land0001',
            'pick0001',
          ])
            '$idStart-0000-0000-0000',
        ]);
      },
    );
  }

  testWidgetsAtScreenshotMoment(
    'pressing a deploy with no feedback behind it opens the deploy queue',
    (tester) async {
      final opened = <String>[];
      await openFactory(
        tester,
        screen: EScreenFixture.ethansIphone,
        feedback: const [],
        onFeedbackSelected: opened.add,
      );
      await tester.tap(find.text('Deploy health'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(DeploysScreen), findsOneWidget);
      expect(opened, isEmpty);
    },
  );

  testWidgetsAtScreenshotMoment(
    'a landed change with a deploy still to queue says so',
    (tester) async {
      await openFactory(
        tester,
        screen: EScreenFixture.macWindow(width: 1384, height: 1221),
        feedback: [
          item(
            'held0001',
            'books',
            'Shelf counts',
            shippedAt: ago(5),
            isShipmentLanded: true,
            notQueued: const [
              UnqueuedDeploy(appId: 'books', platform: DeployPlatform.macos),
            ],
          ),
        ],
      );
      expect(
        find.text('✓ landed\nMac · not queued\nthen: refresh, resolve'),
        findsOneWidget,
      );
    },
  );

  testWidgetsAtScreenshotMoment(
    'items worked as one share a card and take one bay',
    (tester) async {
      await openFactory(
        tester,
        screen: EScreenFixture.macWindow(width: 1384, height: 1221),
        feedback: [
          item('lead0001', 'workbench', 'Factory model', progress: progress()),
          item(
            'join0001',
            'workbench',
            'Release train widget',
            joinedTo: 'lead0001-0000-0000-0000',
          ),
        ],
        timeline: FactoryTimelineRecord(
          sessions: [
            sessionRun(0, ['lead0001', 'join0001'], from: 10, tested: [(6, 4)]),
          ],
          trains: const [],
        ),
      );

      expect(find.text('Factory model'), findsWidgets);
      expect(find.text('+ Release train widget'), findsOneWidget);
      expect(find.textContaining('Sessions · 1 of 4 bays'), findsOneWidget);
      if (autoUpdateGoldenFiles) {
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../screenshots/factory_joint_work.png'),
        );
      }
    },
  );

  testWidgetsAtScreenshotMoment(
    'full test slots nothing waits for stop nothing',
    (tester) async {
      await openFactory(
        tester,
        screen: EScreenFixture.macWindow(width: 1066, height: 1021),
        testRuns: const [
          testingFireChart,
          TestRun(feedbackIds: [], isWaiting: false),
        ],
      );

      expect(find.textContaining('Testing: '), findsNothing);
    },
  );

  testWidgetsAtScreenshotMoment(
    'Testing counts the slots taken, and says which change waits '
    'for one',
    (tester) async {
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

      expect(
        find.textContaining('2 of 2 test slots · 1 waiting'),
        findsOneWidget,
      );
      expect(
        find.text('Waiting to test: 2 stopped · 2 of 2 test slots taken'),
        findsOneWidget,
      );
      for (final label in ['Testing', 'Waiting to test']) {
        expect(
          find.descendant(of: find.byType(BayTile), matching: find.text(label)),
          findsOneWidget,
        );
      }
    },
  );

  for (final (screen, size) in [
    (EScreenFixture.ethansIphone, 'phone'),
    (EScreenFixture.macWindow(width: 1066, height: 1021), 'mac'),
  ]) {
    testWidgetsAtScreenshotMoment(
      'your own session says it waits to test, and a session with one run '
      'going is testing, on the $size',
      (tester) async {
        await openFactory(
          tester,
          screen: screen,
          testRuns: const [
            TestRun(feedbackIds: ['work0001'], isWaiting: true),
            TestRun(feedbackIds: ['work0001'], isWaiting: false),
            TestRun(feedbackIds: [], isWaiting: true, sessionId: 'mine'),
          ],
          agents: const [
            AgentWork(
              sessionId: 'mine',
              name: 'Tidy the shelf',
              state: AgentState.working,
              changedFiles: ['/code/Flutter/books/lib/shelf.dart'],
            ),
          ],
        );

        expect(
          find.descendant(
            of: find.widgetWithText(BeltRow, 'Tidy the shelf'),
            matching: find.text('Waiting to test'),
          ),
          findsOneWidget,
        );
        final Finder bay = find.byType(size == 'phone' ? BayRow : BayTile);
        expect(
          find.descendant(of: bay, matching: find.text('Testing')),
          findsOneWidget,
        );
        final String? renderDir = Platform.environment['RENDER_DIR'];
        if (renderDir != null && autoUpdateGoldenFiles) {
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('$renderDir/waiting_to_test_$size.png'),
          );
        }
      },
    );
  }

  testWidgetsAtScreenshotMoment(
    'the phone says which change waits for a test slot',
    (tester) async {
      await openFactory(
        tester,
        screen: EScreenFixture.ethansIphone,
        testRuns: const [
          TestRun(feedbackIds: ['work0001'], isWaiting: true),
        ],
      );

      final Finder bay = find.byType(BayRow);
      expect(
        find.descendant(of: bay, matching: find.text('Waiting to test')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: bay, matching: find.text('Testing')),
        findsNothing,
      );
    },
  );

  for (final (screen, freeBay) in [
    (EScreenFixture.ethansIphone, 'Bay 4 free · takes'),
    (EScreenFixture.macWindow(width: 1066, height: 1021), 'Bay 4 · free'),
  ]) {
    testWidgetsAtScreenshotMoment('with nothing shipping, $freeBay', (
      tester,
    ) async {
      await openFactory(
        tester,
        screen: screen,
        deployQueue: const DeployQueue(),
        isTrainRunning: false,
      );
      expect(find.textContaining(freeBay), findsOneWidget);
      expect(find.textContaining('held for the'), findsNothing);
    });
  }

  testWidgetsAtScreenshotMoment(
    'on the phone the bays and the belt stack down the screen',
    (tester) async {
      await openFactory(tester, screen: EScreenFixture.ethansIphone);
      // The bays' history below says the names again.
      double top(String text) =>
          tester.getTopLeft(find.textContaining(text).first).dy;

      final List<String> downTheScreen = [
        'Merging: 1 stopped · one train at a time',
        'Waits for you',
        'Sessions · 3 of 4 bays',
        'FIRE age chart',
        'Series grouping',
        'Deploy log search',
        'Bay 4 held for the release train',
        'Factory · no session',
        'Hang grip log',
        'On the train · 4m, usual 3m',
        'Rest timer under sets',
        'Symptom filter',
      ];
      expect(
        downTheScreen.map(top),
        orderedEquals(downTheScreen.map(top).toList()..sort()),
      );
      expect(find.textContaining('running long'), findsOneWidget);
      expect(find.text('iPhone, ~3m'), findsOneWidget);
    },
  );

  testWidgetsAtScreenshotMoment(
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

  for (final (screen, size, link) in [
    (EScreenFixture.ethansIphone, 'phone', 'Deploys ›'),
    (
      EScreenFixture.macWindow(width: 1066, height: 1021),
      'Mac',
      'Deploy queue ›',
    ),
  ]) {
    testWidgetsAtScreenshotMoment(
      'the deploy queue and past deploys open from the $size',
      (tester) async {
        await openFactory(tester, screen: screen);
        await tester.ensureVisible(find.text(link));
        await tester.pump();
        await tester.tap(find.text(link));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(DeploysScreen), findsOneWidget);
      },
    );
  }

  testWidgetsAtScreenshotMoment(
    'deploys are listed in queue order, and one behind another is '
    'stopped',
    (tester) async {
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
      expect(
        find.textContaining('1 stopped · one deploy at a time'),
        findsOneWidget,
      );
    },
  );

  testWidgetsAtScreenshotMoment(
    'a change running over its usual time moves the estimate and '
    'keeps the first one',
    (tester) async {
      await openFactory(
        tester,
        screen: EScreenFixture.macWindow(width: 1066, height: 1021),
      );

      // Started 31 minutes ago with a usual 25, so it was due at 6:39; it still
      // has a train (3m) and a deploy (4m) to go.
      expect(find.textContaining('~6:52'), findsWidgets);
      expect(find.textContaining('was 6:39'), findsOneWidget);
    },
  );

  testWidgetsAtScreenshotMoment(
    'the running train is as long as what it checks takes',
    (tester) async {
      await openFactory(
        tester,
        screen: EScreenFixture.ethansIphone,
        usualRunningTrain: const Duration(minutes: 17),
      );

      expect(find.text('On the train · 4m, usual 17m'), findsOneWidget);
    },
  );

  testWidgetsAtScreenshotMoment(
    'an unreadable feedback service is said, with deploys still '
    'shown',
    (tester) async {
      await openFactory(
        tester,
        screen: EScreenFixture.ethansIphone,
        isReachable: () => false,
      );

      expect(find.textContaining('Feedback is missing'), findsOneWidget);
      expect(find.text('Deploy health'), findsOneWidget);
    },
  );

  testWidgetsAtScreenshotMoment('nothing in flight says so', (tester) async {
    EScreenFixture.ethansIphone.apply(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: ETheme.material3Dark,
        home: FactoryScreen(
          onFeedbackSelected: (_) {},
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

  testWidgetsAtScreenshotMoment(
    'a session, its train and its install each tell about themselves',
    (tester) async {
      final List<String> opened = [];
      await openFactory(
        tester,
        screen: EScreenFixture.macWindow(width: 1384, height: 1221),
        onFeedbackSelected: opened.add,
        deployHistory: [
          DeployRunRecord(
            runId: 'run-health',
            projectId: 'health',
            projectName: 'health',
            platform: DeployPlatform.ios,
            force: false,
            status: DeployJobStatus.succeeded,
            startedAt: ago(3),
            finishedAt: ago(1),
          ),
        ],
        deployQueue: const DeployQueue(),
        feedback: [
          item(
            'gant0001',
            'health',
            'Trend line for sleep',
            status: FeedbackStatus.resolved,
            startedMinutesAgo: 40,
            resolvedAt: ago(2),
            shippedAt: ago(10),
          ),
        ],
        timeline: FactoryTimelineRecord(
          sessions: [
            SessionRun(
              bay: 0,
              itemIds: const ['gant0001-0000-0000-0000'],
              startedAt: ago(40),
              endedAt: ago(10),
              testRuns: [TimelineSpan(from: ago(30), to: ago(20))],
            ),
          ],
          trains: [
            TrainRun(
              startedAt: ago(9),
              endedAt: ago(3),
              itemIdStarts: const ['gant0001'],
              deployJobIds: const ['run-health'],
              testRuns: [TimelineSpan(from: ago(8), to: ago(4))],
            ),
          ],
        ),
      );
      expect(find.text('Train'), findsOneWidget);
      expect(find.text('iPhone'), findsOneWidget);
      expect(find.text('Mac'), findsNothing);
      await tester.tap(find.byTooltip('Health: Trend line for sleep'));
      await tester.pumpAndSettle();
      expect(find.textContaining('30m · 10m of it testing'), findsOneWidget);
      await tester.tap(find.text('Open in Feedback ›'));
      await tester.pumpAndSettle();
      expect(opened, ['gant0001-0000-0000-0000']);
      expect(find.text('Open in Feedback ›'), findsNothing);

      await tester.tap(find.byTooltip(RegExp(r'train\nHealth: Trend')));
      await tester.pumpAndSettle();
      expect(find.text('6m · 1 aboard'), findsOneWidget);
      expect(find.text('Open release train ›'), findsNothing);
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();
      expect(find.text('6m · 1 aboard'), findsNothing);

      await tester.tap(find.byTooltip('Health on iPhone: Succeeded'));
      await tester.pumpAndSettle();
      expect(find.text('Open Deploys ›'), findsOneWidget);
    },
  );

  test('a train carries the last session with its item before it left', () {
    TimelineBar stretch(DateTime from, DateTime until) => TimelineBar(
      items: [
        TimelineItem(
          feedback: item('ship0001', 'health', 'Sleep chart'),
          title: 'Sleep chart',
          iconPngBytes: null,
        ),
      ],
      startedAt: from,
      until: until,
      isOngoing: false,
      expectedBy: null,
      testRuns: const [],
    );
    final TimelineBar sentBack = stretch(ago(90), ago(80));
    final TimelineBar shipped = stretch(ago(70), ago(50));
    final TimelineBar later = stretch(ago(20), ago(10));
    final TimelineBar train = stretch(ago(45), ago(30));
    final timeline = FactoryTimeline(
      bays: [
        [sentBack, later],
        [shipped],
      ],
      trains: [train],
      deploys: const [],
      from: ago(120),
      to: now,
      now: now,
    );

    expect(
      [
        for (final carried in timeline.sessionsCarriedBy(train))
          (carried.session, carried.bay),
      ],
      [(shipped, 1)],
    );
  });

  test('the timeline keeps the past day, cut where it begins', () {
    SessionRun session({required int from, int? to, int bay = 0}) => SessionRun(
      bay: bay,
      itemIds: const ['work0001-0000-0000-0000'],
      startedAt: ago(from),
      endedAt: to == null ? null : ago(to),
      testRuns: [TimelineSpan(from: ago(from), to: ago(from - 30))],
    );
    final timeline = FactoryTimeline.from(
      record: FactoryTimelineRecord(
        sessions: [
          session(from: 1600, to: 1500),
          session(from: 1450, to: 1400),
          session(from: 60, bay: 1),
        ],
        trains: const [],
      ),
      feedback: const [],
      expectedBy: {'work0001-0000-0000-0000': ago(-20)},
      titleOf: (item) => item.message,
      iconOf: (_) => null,
      deploys: const [],
      now: now,
    );

    expect(timeline.sessionCount, 2);
    expect(timeline.bays[0].single.length, const Duration(minutes: 40));
    expect(timeline.bays[0].single.tested, const Duration(minutes: 20));
    expect(timeline.bays[0].single.expectedBy, isNull);
    expect(timeline.bays[1].single.isOngoing, isTrue);
    expect(timeline.bays[1].single.expectedBy, ago(-20));
  });

  testWidgetsAtScreenshotMoment(
    'the intake switch and the emergency stop say what they do',
    (tester) async {
      await openFactory(
        tester,
        screen: EScreenFixture.macWindow(width: 1384, height: 1221),
      );

      expect(
        find.byTooltip(
          'Close it and nothing new starts: no session, test run or deploy. '
          'Work under way finishes.',
        ),
        findsOneWidget,
      );
      // Side by side in the top bar.
      final Finder topBar = find.byType(EAppHeader);
      final Finder intake = find.descendant(
        of: topBar,
        matching: find.byType(Switch),
      );
      final Finder stop = find.descendant(
        of: topBar,
        matching: find.text('Emergency stop'),
      );
      expect(
        tester.getCenter(intake).dy,
        closeTo(tester.getCenter(stop).dy, 2),
      );
      expect(
        tester.getTopLeft(stop).dx - tester.getTopRight(intake).dx,
        inInclusiveRange(0, 60),
      );

      await tester.tap(stop);
      await tester.pumpAndSettle();
      expect(find.text('Emergency stop?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    },
  );

  testWidgetsAtScreenshotMoment(
    'one owner is stopped only once confirmed, and the daemon '
    'offers no stop',
    (tester) async {
      final List<String?> stoppedOwnerIds = await openFactory(
        tester,
        screen: EScreenFixture.ethansIphone,
      );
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
      expect(stoppedOwnerIds, ['session:1f2e3d4c']);
    },
  );
}

Uint8List? _iconOf(String app) {
  final file = File('test/support/app_icons/$app.png');
  return file.existsSync() ? file.readAsBytesSync() : null;
}
