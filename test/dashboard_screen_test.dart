import 'dart:async';
import 'dart:io';

import 'package:ethan_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/checks/slow_checks.dart';
import 'package:workbench/dashboard/dashboard_feed.dart';
import 'package:workbench/dashboard/dashboard_report.dart';
import 'package:workbench/dashboard/dashboard_screen.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy_run_record.dart';
import 'package:workbench/deploy/deploy_trigger.dart';
import 'package:workbench/factory/factory_gantt.dart';
import 'package:workbench/factory/factory_timeline_record.dart';
import 'package:workbench/feedback/feedback_status.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/feedback/received_feedback_feed.dart';
import 'package:workbench/projects/project_app_icon_tile.dart';
import 'package:workbench/projects/workbench_project.dart';
import 'package:workbench/self_improvement/self_improvement_status.dart';

import 'support/feedback_service_sample.dart';
import 'support/projects_screen_sample.dart';

void main() {
  MeasureSeries series(
    DashboardMeasure measure,
    List<double> values, {
    String? subject,
    double? limit,
  }) {
    final now = screenshotMoment;
    return MeasureSeries(
      measure: measure,
      subject: subject,
      limit: limit,
      hours: [
        for (final (index, value) in values.indexed)
          MeasurePoint(
            now.subtract(Duration(hours: values.length - index)),
            value,
          ),
      ],
      days: [
        for (final (index, value) in values.indexed)
          MeasurePoint(
            DateTime(now.year, now.month, now.day - values.length + index + 1),
            value,
          ),
      ],
      evidence: [
        MeasureEvidence(
          at: now.subtract(const Duration(hours: 3)),
          label: 'Show the rest timer under the set list',
          value: values.last,
        ),
      ],
    );
  }

  final report = DashboardReport(
    readAt: screenshotMoment,
    room: DashboardRoom(
      busyBays: 1,
      bayLimit: 3,
      freeDiskGB: 52,
      claude: ClaudePlanLimits(
        sessionUsed: 8,
        weeklyUsed: 12,
        weeklyResetsAt: screenshotMoment.add(const Duration(days: 4)),
        readAt: screenshotMoment,
      ),
    ),
    changes: [
      DashboardChange(
        title: 'workbench iPhone install',
        failure: 'Code signing failed',
        failedAt: screenshotMoment.subtract(const Duration(minutes: 90)),
        at: screenshotMoment.subtract(const Duration(minutes: 16)),
      ),
      DashboardChange(
        title: 'Any alert on the Dashboard can now be dismissed.',
        at: screenshotMoment.subtract(const Duration(minutes: 40)),
        feedbackId: 'lane0001-0000-0000-0000',
      ),
      DashboardChange(
        title: 'Timed the release train from its records.',
        at: screenshotMoment.subtract(const Duration(minutes: 70)),
        feedbackId: 'lane0002-0000-0000-0000',
        isUnderTheHood: true,
      ),
      DashboardChange(
        title: 'Books can now be sorted by date finished.',
        at: screenshotMoment.subtract(const Duration(days: 3)),
        feedbackId: 'lane0003-0000-0000-0000',
      ),
    ],
    selfImprovement: SelfImprovementStatus(
      isOn: true,
      holdingBack: 'One pass a day at most.',
      limits: ClaudePlanLimits(
        sessionUsed: 15,
        weeklyUsed: 22,
        weeklyResetsAt: screenshotMoment.add(const Duration(days: 4)),
        readAt: screenshotMoment.subtract(const Duration(minutes: 5)),
      ),
      passes: [
        ImprovementPass(
          feedbackId: 'lane0003-0000-0000-0000',
          area: ImprovementArea.testValue,
          app: 'workouts',
          measure: 'test time a day',
          unit: 'min',
          before: 12.4,
          after: 9,
          filedAt: screenshotMoment.subtract(const Duration(days: 1)),
          resolvedAt: screenshotMoment.subtract(const Duration(hours: 20)),
          hasShipped: true,
          changeSummary: 'Merged two tests that opened the same rest timer.',
          tokens: 1240000,
        ),
      ],
    ),
    alerts: [
      DashboardAlert(
        cause: 'deploy:books:ios',
        kind: AlertKind.failed,
        title: 'books iOS install',
        detail: 'The phone timed out while the app was being installed on it',
        grain: DashboardGrain.factory,
        since: screenshotMoment.subtract(const Duration(minutes: 12)),
        evidence: AlertEvidence.deploys,
      ),
      DashboardAlert(
        cause: 'limit:appStartup:workouts',
        kind: AlertKind.overLimit,
        title: 'workouts startup',
        detail: '1.90 s, limit 1.50 s',
        grain: DashboardGrain.apps,
        since: screenshotMoment.subtract(const Duration(days: 3)),
      ),
    ],
    series: [
      series(
        DashboardMeasure.appStartup,
        [1.2, 1.3, 1.25, 1.4, 1.6, 1.8, 1.9],
        subject: 'workouts',
        limit: 1.5,
      ),
      series(DashboardMeasure.appMemory, [
        175,
        182,
        178,
        181,
        180,
      ], subject: 'books'),
      series(DashboardMeasure.tokensPerItem, [2.1, 1.8, 1.9, 1.5, 1.2]),
      series(DashboardMeasure.messageToInstalled, [62, 55, 48, 44, 38]),
      series(DashboardMeasure.testTime, [9.5, 8.1, 7.4, 6.6, 6.1]),
      series(DashboardMeasure.freeDisk, [140, 132, 128, 131, 120]),
      series(DashboardMeasure.memoryUsed, [10.2, 11.4, 9.8, 10.9, 10.1]),
    ],
    sessions: const [
      DashboardSession(
        name: 'Rest timer',
        state: 'working',
        detail: 'Running tests',
      ),
    ],
  );

  DateTime ago(int minutes) =>
      screenshotMoment.subtract(Duration(minutes: minutes));

  // Each stretch of work: its bay, item, app, what was asked, and the minutes
  // ago it began and ended.
  const work = [
    (0, 'lane0001', 'workouts', 'Rest timer under the sets', 260, 205),
    (1, 'lane0002', 'books', 'Shelf by series', 240, 190),
    (2, 'lane0003', 'finances', 'FIRE age on the header', 215, 130),
    (0, 'lane0004', 'health', 'Trend line for sleep', 180, 118),
    (3, 'lane0005', 'workbench', 'Deploy log filter', 150, 96),
    (1, 'lane0006', 'workouts', 'Hang grip in the log', 140, 84),
    (2, 'lane0007', 'books', 'Sort by last read', 100, 52),
    (0, 'lane0008', 'finances', 'Rule from a payee', 74, null),
    (1, 'lane0009', 'health', 'Note tags', 46, null),
  ];

  // Each release train: when it left and got back, and the apps it installed.
  const trains = [
    (196, 172, ['workouts', 'books']),
    (112, 88, ['finances', 'health']),
    (48, 30, ['workbench', 'workouts']),
  ];

  final List<WorkbenchProject> projects = [
    for (final app in ['books', 'finances', 'health', 'workbench', 'workouts'])
      WorkbenchProject(
        projectId: app,
        name: app,
        path: '/code/Flutter/$app',
        platforms: const {DeployPlatform.ios, DeployPlatform.macos},
        iconPngBytes: File('test/support/app_icons/$app.png').readAsBytesSync(),
      ),
  ];

  final installs = [
    for (final (departed, returned, apps) in trains)
      for (final (index, app) in apps.indexed)
        for (final platform in [DeployPlatform.ios, DeployPlatform.macos])
          DeployRunRecord(
            runId: '$app-${platform.name}-$departed',
            projectId: app,
            projectName: app,
            platform: platform,
            force: false,
            status: DeployJobStatus.succeeded,
            startedAt: ago(returned - 2 - index * 9),
            finishedAt: ago(returned - 8 - index * 9),
          ),
  ];

  final timeline = FactoryTimelineRecord(
    sessions: [
      for (final (bay, id, _, _, from, to) in work)
        SessionRun(
          bay: bay,
          itemIds: ['$id-0000-0000-0000'],
          startedAt: ago(from),
          endedAt: to == null ? null : ago(to),
          testRuns: [TimelineSpan(from: ago(from - 12), to: ago(from - 22))],
        ),
    ],
    trains: [
      for (final (departed, returned, apps) in trains)
        TrainRun(
          startedAt: ago(departed),
          endedAt: ago(returned),
          itemIdStarts: [
            for (final (_, id, app, _, _, to) in work)
              if (apps.contains(app) && to != null && to > departed) id,
          ],
          deployJobIds: [
            for (final app in apps)
              for (final platform in ['ios', 'macos'])
                '$app-$platform-$departed',
          ],
          testRuns: [
            TimelineSpan(from: ago(departed - 2), to: ago(returned + 4)),
          ],
        ),
    ],
  );

  final received = [
    for (final (_, id, app, asked, from, to) in work)
      ReceivedFeedback(
        id: '$id-0000-0000-0000',
        app: app,
        message: asked,
        summary: asked,
        sentAt: ago(from + 1),
        platform: 'iOS 430x932',
        status: to == null ? FeedbackStatus.working : FeedbackStatus.resolved,
        hasScreenshot: false,
        startedAt: ago(from),
        resolvedAt: to == null ? null : ago(to - 10),
      ),
  ];

  /// A factory with a busy past few hours, read by the Dashboard's lanes.
  DeployTrigger busyFactory({
    Future<void> Function()? onTimelineRead,
    Future<void> Function(bool isOn)? switchSelfImprovement,
  }) => sampleDeployTrigger(
    projects,
    fetchDashboard: () async => report,
    factoryTimeline: timeline,
    deployHistory: installs,
    onTimelineRead: onTimelineRead,
    switchSelfImprovement: switchSelfImprovement,
    slowChecks: const SlowChecks(
      ranked: [
        SlowTestFile(
          project: 'workbench',
          file: 'test/feedback_screen_test.dart',
          typicalRun: Duration(seconds: 92),
          slowestTest: 'a long conversation keeps its place',
          slowestTestRun: Duration(seconds: 11),
          weekTotal: Duration(hours: 5, minutes: 40),
        ),
      ],
      costliestSuite: null,
      loadAverage: 3,
      coreCount: 8,
      testRunsNow: 1,
    ),
  );

  Future<void> showDashboard(
    WidgetTester tester, {
    required DeployTrigger trigger,
    required Future<void> Function(ERenderedScreen rendered) body,
    EScreenFixture screen = EScreenFixture.ethansIphone,
    ValueNotifier<bool>? isOnScreen,
    List<Map<String, dynamic>>? dismissals,
    DateTime? dashboardMark,
    ValueChanged<String>? onFeedbackSelected,
  }) async {
    final feedbackService = sampleFeedbackService(
      received: received,
      dismissals: dismissals ?? [],
      dashboardMark: dashboardMark,
    );
    final dashboard = DashboardFeed(
      trigger: trigger,
      homeServer: feedbackService,
    );
    final feedback = ReceivedFeedbackFeed(feedbackService);
    // The app colors are read from the icons in real time.
    await tester.runAsync(
      () => Future.wait([
        for (final project in projects)
          ProjectAppIconTile.titleColor(project.iconPngBytes!),
      ]),
    );
    final screenShown = DashboardScreen(
      dashboard: dashboard,
      trigger: trigger,
      feedback: feedback,
      onFeedbackSelected: onFeedbackSelected ?? (_) {},
    );
    await ERenderedScreen.show(
      tester,
      screen: screen,
      home: isOnScreen == null
          ? screenShown
          : ValueListenableBuilder(
              valueListenable: isOnScreen,
              builder: (_, isEnabled, _) =>
                  TickerMode(enabled: isEnabled, child: screenShown),
            ),
      body: body,
    );
    await tester.pumpWidget(const SizedBox());
    dashboard.dispose();
    feedback.dispose();
  }

  testWidgetsAtScreenshotMoment('Improve itself shows its last pass and can be '
      'switched off', (tester) async {
    final List<bool> switched = [];
    await showDashboard(
      tester,
      trigger: busyFactory(
        switchSelfImprovement: (isOn) async => switched.add(isOn),
      ),
      body: (rendered) async {
        await tester.ensureVisible(find.text('Improve itself'));
        await rendered.settle();
        expect(
          find.text('Claude: week 22% used, 43% gone · 5-hour 15% used'),
          findsOneWidget,
        );
        expect(
          find.text('test time a day: 12.4 → 9 min · shipped · 1.2M tokens'),
          findsOneWidget,
        );
        await tester.tap(find.byType(Switch));
        await rendered.settle();
        expect(switched, [false]);
      },
    );
  });

  for (final (name, screen) in [
    ('phone', EScreenFixture.ethansIphone),
    ('narrow', EScreenFixture.macWindow(width: 760, height: 700)),
    ('wide', EScreenFixture.macWindow(width: 1400, height: 800)),
  ]) {
    testWidgetsAtScreenshotMoment('room, alerts, lanes, then grains, on the '
        '$name', (tester) async {
      await showDashboard(
        tester,
        screen: screen,
        trigger: busyFactory(),
        body: (rendered) async {
          final double alertsBottom = tester
              .getBottomLeft(find.text('Send to iPhone', skipOffstage: false))
              .dy;
          final Rect lanes = tester.getRect(find.byType(FactoryGantt));
          expect(lanes.top, greaterThan(alertsBottom));
          expect(
            tester.getTopLeft(find.text('Room for more work')).dy,
            lessThan(tester.getTopLeft(find.text('Needs you').first).dy),
          );
          expect(
            tester.getTopLeft(find.text('Past 24 hours')).dy,
            greaterThan(lanes.bottom),
          );
          expect(
            tester.getTopLeft(find.text('Factory')).dy,
            greaterThan(lanes.bottom),
          );
          expect(tester.takeException(), isNull);
          await rendered.captureScrolled('dashboard_$name');

          await tester.ensureVisible(find.text('Slow checks ›'));
          await rendered.settle();
          await tester.tap(find.text('Slow checks ›'));
          await rendered.settle();
          expect(find.textContaining('feedback_screen_test'), findsOneWidget);
          await rendered.capture('dashboard_slow_checks_$name');
          tester.state<NavigatorState>(find.byType(Navigator)).pop();
          await rendered.settle();

          await tester.ensureVisible(find.byTooltip('Dismiss').first);
          await rendered.settle();
          await tester.tap(find.byTooltip('Dismiss').first);
          await rendered.settle();
          expect(find.byTooltip('Dismiss'), findsOneWidget);
          await tester.tap(find.text('1 dismissed'));
          await rendered.settle();
          expect(tester.takeException(), isNull);
          await rendered.capture('dashboard_dismissed_$name');
          await tester.tap(find.byTooltip('Restore'));
          await rendered.settle();
          expect(find.byTooltip('Dismiss'), findsNWidgets(2));
          expect(find.textContaining(RegExp(r'^\d+ dismissed')), findsNothing);

          Future<void> open(String grain) async {
            // A lane for the Mac's installs is labeled like the Mac grain.
            await tester.ensureVisible(find.text(grain).last);
            await rendered.settle();
            await tester.tap(find.text(grain).last);
            await rendered.settle();
          }

          await open('Apps');
          expect(find.text('Workouts'), findsOneWidget);
          await rendered.capture('dashboard_apps_$name');
          for (final grain in ['Mac', 'Agents', 'Factory']) {
            tester.state<NavigatorState>(find.byType(Navigator)).pop();
            await rendered.settle();
            await open(grain);
            expect(find.byType(FactoryGantt), findsNothing);
            await rendered.capture('dashboard_${grain.toLowerCase()}_$name');
          }
        },
      );
    });
  }

  testWidgetsAtScreenshotMoment(
    'a dismissal made elsewhere hides its alert until it happens again',
    (tester) async {
      final DashboardAlert failed = report.alerts.first;
      var raised = report;
      await showDashboard(
        tester,
        dismissals: [
          {
            'alert': failed.toJson(),
            'dismissedAt': screenshotMoment.toUtc().toIso8601String(),
          },
        ],
        trigger: sampleDeployTrigger(
          projects,
          fetchDashboard: () async => raised,
          factoryTimeline: timeline,
        ),
        body: (rendered) async {
          expect(find.byTooltip('Dismiss'), findsOneWidget);
          expect(find.text('1 dismissed'), findsOneWidget);

          raised = DashboardReport(
            readAt: screenshotMoment,
            alerts: [
              DashboardAlert.fromJson({
                ...failed.toJson(),
                'occurrence': 'failed again',
              }),
              report.alerts.last,
            ],
            series: report.series,
            sessions: report.sessions,
          );
          await tester.pump(const Duration(seconds: 30));
          await rendered.settle();
          expect(find.byTooltip('Dismiss'), findsNWidgets(2));
          expect(find.textContaining(RegExp(r'^\d+ dismissed')), findsNothing);
        },
      );
    },
  );

  testWidgetsAtScreenshotMoment('since the last look, shows what came after '
      'it and folds what has nothing to see', (tester) async {
    final List<String> opened = [];
    await showDashboard(
      tester,
      trigger: busyFactory(),
      dashboardMark: screenshotMoment.subtract(const Duration(hours: 2)),
      onFeedbackSelected: opened.add,
      body: (rendered) async {
        expect(find.textContaining('Since '), findsOneWidget);
        expect(find.text('Fixed'), findsOneWidget);
        expect(find.textContaining('sorted by date finished'), findsNothing);
        expect(find.textContaining('Timed the release'), findsNothing);

        await tester.ensureVisible(find.text('1 under the hood'));
        await rendered.settle();
        await tester.tap(find.text('1 under the hood'));
        await rendered.settle();
        await tester.tap(find.textContaining('Timed the release'));
        expect(opened, ['lane0002-0000-0000-0000']);
        await rendered.capture('dashboard_since_phone');
      },
    );
  });

  testWidgetsAtScreenshotMoment(
    'the alerts and cards show while the lanes are still being read',
    (tester) async {
      final answered = Completer<void>();
      await showDashboard(
        tester,
        trigger: busyFactory(onTimelineRead: () => answered.future),
        body: (rendered) async {
          expect(find.byTooltip('Dismiss'), findsNWidgets(2));
          expect(find.text('Factory'), findsOneWidget);
          expect(find.text('Reading the past 24 hours'), findsOneWidget);
          await rendered.capture('dashboard_reading_phone');

          answered.complete();
          await rendered.settle();
          expect(find.byType(FactoryGantt), findsOneWidget);
        },
      );
    },
  );

  testWidgetsAtScreenshotMoment(
    'the lanes are read only while the Dashboard is on screen',
    (tester) async {
      var reads = 0;
      final isOnScreen = ValueNotifier(false);
      await showDashboard(
        tester,
        isOnScreen: isOnScreen,
        trigger: busyFactory(onTimelineRead: () async => reads++),
        body: (rendered) async {
          await tester.pump(const Duration(minutes: 20));
          expect(reads, 0);

          isOnScreen.value = true;
          await rendered.settle();
          expect(reads, 1);
          await tester.pump(const Duration(minutes: 5));
          await rendered.settle();
          expect(reads, 2);

          for (final state in [
            AppLifecycleState.inactive,
            AppLifecycleState.hidden,
          ]) {
            tester.binding.handleAppLifecycleStateChanged(state);
          }
          await tester.pump(const Duration(minutes: 20));
          expect(reads, 2);
          // The states an app passes through on its way back.
          for (final state in [
            AppLifecycleState.inactive,
            AppLifecycleState.resumed,
          ]) {
            tester.binding.handleAppLifecycleStateChanged(state);
          }

          isOnScreen.value = false;
          await tester.pump();
          await tester.pump(const Duration(minutes: 20));
          expect(reads, 2);
        },
      );
    },
  );

  testWidgetsAtScreenshotMoment('a later read that fails keeps the lanes', (
    tester,
  ) async {
    var isAnswering = true;
    await showDashboard(
      tester,
      trigger: busyFactory(
        onTimelineRead: () async {
          if (!isAnswering) throw const SocketException('asleep');
        },
      ),
      body: (rendered) async {
        isAnswering = false;
        await tester.pump(const Duration(minutes: 5));
        await rendered.settle();
        expect(
          find.textContaining('Could not read the bays again'),
          findsOneWidget,
        );
        expect(find.byType(FactoryGantt), findsOneWidget);
      },
    );
  });
}
