import 'dart:io';

import 'package:ethan_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/checks/slow_checks.dart';
import 'package:workbench/checks/test_temp_files.dart';
import 'package:workbench/dashboard/dashboard_feed.dart';
import 'package:workbench/dashboard/dashboard_report.dart';
import 'package:workbench/dashboard/dashboard_screen.dart';
import 'package:workbench/dashboard/parts_chart.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy_trigger.dart';
import 'package:workbench/factory/session_bays/session_bays_screen.dart';
import 'package:workbench/feedback/feedback_status.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/feedback/received_feedback_feed.dart';
import 'package:workbench/claude_limits/claude_plan_limits.dart';
import 'package:workbench/projects/project_app_icon_tile.dart';
import 'package:workbench/projects/workbench_project.dart';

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
          feedbackId: measure == DashboardMeasure.messageToInstalled
              ? 'lane0006-0000-0000-0000'
              : null,
        ),
      ],
    );
  }

  final report = DashboardReport(
    readAt: screenshotMoment,
    room: DashboardRoom(
      busyBays: 1,
      bayLimit: 3,
      freeDiskGB: 44,
      diskSizeGB: 460,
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
      for (final (app, values) in const [
        ('workbench', <double>[0.55, 0.5, 0.52, 0.48, 0.5, 0.47, 0.5]),
        ('finances', <double>[1.12, 1.1, 1.14, 1.08, 1.1, 1.07, 1.08]),
        ('workouts', <double>[1.2, 1.22, 1.2, 1.25, 1.6, 1.82, 1.9]),
        ('books', <double>[0.9, 0.92, 0.88, 0.9, 0.87, 0.86, 0.88]),
        ('health', <double>[0.72, 0.7, 0.71, 0.69, 0.7, 0.68, 0.7]),
      ])
        series(
          DashboardMeasure.appStartup,
          values,
          subject: app,
          limit: app == 'workouts' ? 1.5 : null,
        ),
      for (final (app, values) in const [
        ('workbench', <double>[330, 322, 318, 325, 310, 306, 300]),
        ('finances', <double>[236, 240, 238, 244, 241, 243, 242]),
        ('workouts', <double>[205, 207, 204, 208, 206, 210, 209]),
        ('books', <double>[176, 174, 178, 175, 173, 174, 172]),
        ('health', <double>[140, 143, 141, 139, 142, 140, 141]),
      ])
        series(DashboardMeasure.appMemory, values, subject: app),
      for (final (app, values) in const [
        ('workbench', <double>[3.4, 3.1, 3.6, 3.3, 2.4, 2.2, 2.1]),
        ('finances', <double>[1.3, 1.1, 1.2, 1.4, 1.2, 1.3, 1.2]),
        ('workouts', <double>[0.8, 0.9, 0.7, 0.8, 0.8, 0.9, 0.8]),
        ('books', <double>[0.5, 0.4, 0.5, 0.4, 0.5, 0.4, 0.4]),
        ('health', <double>[1.7, 1.9, 1.6, 1.8, 1.7, 1.6, 1.7]),
      ])
        series(DashboardMeasure.appProcessor, values, subject: app),
      for (final (app, values) in const [
        ('workbench', <double>[66, 66, 67, 68, 68, 69, 69]),
        ('finances', <double>[44, 44, 44, 45, 45, 45, 45]),
        ('workouts', <double>[51, 51, 52, 52, 53, 53, 53]),
        ('books', <double>[37, 37, 37, 37, 37, 37, 37]),
        ('health', <double>[41, 41, 41, 41, 42, 42, 42]),
      ])
        series(DashboardMeasure.appSize, values, subject: app),
      for (final (app, values) in const [
        ('workbench', <double>[61, 48, 70, 66, 39, 80, 62]),
        ('finances', <double>[22, 30, 14, 18, 26, 12, 41]),
        ('workouts', <double>[12, 16, 22, 9, 14, 20, 24]),
        ('books', <double>[8, 0, 6, 12, 5, 9, 13]),
      ])
        series(DashboardMeasure.tokensUsed, values, subject: app),
      for (final (app, values) in const [
        ('workbench', <double>[4, 5, 4, 6, 3, 9, 2]),
        ('finances', <double>[3, 3, 2, 3, 2, 5, 1.2]),
        ('workouts', <double>[2, 3, 2, 3, 1, 3, 0.5]),
        ('ethan_ui', <double>[0.5, 0.6, 0.4, 0.7, 0.2, 0.5, 0.3]),
      ])
        series(DashboardMeasure.testTime, values, subject: app),
      for (final (app, values) in const [
        ('waiting', <double>[25, 35, 28, 35, 38, 20, 5]),
        ('building', <double>[40, 42, 44, 45, 42, 30, 22]),
        ('testing', <double>[22, 24, 21, 30, 26, 14, 9]),
        ('shipping', <double>[8, 9, 7, 10, 9, 6, 7]),
      ])
        series(DashboardMeasure.installTimePart, values, subject: app),
      series(DashboardMeasure.messageToInstalled, [
        95,
        110,
        100,
        120,
        115,
        70,
        43,
      ]),
      series(DashboardMeasure.tokensPerItem, [18, 19, 17, 18, 15, 13, 12]),
      series(DashboardMeasure.trainTime, [6, 7, 5, 8, 4, 3, 3]),
      series(DashboardMeasure.testQueueWait, [40, 32, 51, 20, 12, 30, 9]),
      series(DashboardMeasure.deployFailures, [4, 3, 6, 2, 5, 3, 2]),
      series(DashboardMeasure.deploysWorked, [60, 82, 71, 90, 66, 102, 72]),
      series(DashboardMeasure.freeDisk, [53, 55, 51, 50, 47, 46, 44]),
      series(DashboardMeasure.memoryUsed, [10.2, 11.4, 9.8, 10.9, 10.1]),
      series(DashboardMeasure.swap, [1.2, 2.4, 1.8, 3.1, 2.2]),
      series(DashboardMeasure.processor, [22, 30, 25, 28, 24, 26, 25]),
    ],
    sessions: const [
      DashboardSession(
        name: 'Rest timer',
        state: 'working',
        detail: 'Running tests',
        feedbackId: 'lane0006-0000-0000-0000',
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

  final received = [
    for (final (_, id, app, asked, from, to) in work)
      ReceivedFeedback(
        id: '$id-0000-0000-0000',
        app: app,
        message: id == 'lane0006'
            ? 'Show which grip I used when I look back at a hang.'
            : asked,
        summary: asked,
        sentAt: ago(from + 1),
        platform: 'iOS 430x932',
        status: to == null ? FeedbackStatus.working : FeedbackStatus.resolved,
        hasScreenshot: false,
        hasBeforeScreenshot: id == 'lane0006',
        hasAfterScreenshot: id == 'lane0006',
        startedAt: ago(from),
        resolvedAt: to == null ? null : ago(to - 10),
      ),
  ];

  DeployTrigger busyFactory({
    Future<void> Function(DateTime since)? onTimelineRead,
    TestTempFiles? testTempFiles,
  }) => sampleDeployTrigger(
    projects,
    fetchDashboard: () async => report,
    testTempFiles:
        testTempFiles ??
        TestTempFiles(
          ongoing: [
            OngoingTestTempFolder(
              project: 'workbench',
              startedAt: screenshotMoment.subtract(const Duration(seconds: 70)),
              bytes: 340 << 20,
              feedbackIds: const ['lane0006'],
            ),
            OngoingTestTempFolder(
              project: 'books',
              startedAt: screenshotMoment.subtract(const Duration(seconds: 35)),
              bytes: 260 << 20,
              isForTrain: true,
            ),
          ],
          notYetRemovedBytes: 0,
          deadRuns: [
            for (var index = 0; index < 7; index++)
              DeadTestRun(
                project: index == 2 ? 'books' : 'workbench',
                startedAt: ago(300 + 790 * index),
                bytes: (505 - 40 * index) << 20,
                death: index == 2
                    ? TestRunDeath.runnerGone
                    : TestRunDeath.outputCut,
              ),
          ],
        ),
    onTimelineRead: onTimelineRead,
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
      home: screenShown,
      body: (rendered) async {
        // The screen takes the colors one app at a time, each in a turn of the
        // real event loop, which settling gives only a screen with pictures.
        for (final _ in projects) {
          await tester.runAsync(() => Future<void>(() {}));
          await tester.pump();
        }
        await body(rendered);
      },
    );
    await tester.pumpWidget(const SizedBox());
    dashboard.dispose();
    feedback.dispose();
  }

  for (final (name, screen) in [
    ('phone', EScreenFixture.ethansIphone),
    ('narrow', EScreenFixture.macWindow(width: 760, height: 700)),
    ('wide', EScreenFixture.macWindow(width: 1400, height: 800)),
  ]) {
    testWidgetsAtScreenshotMoment('room, alerts, session bays, then grains, '
        'on the $name', (tester) async {
      var timelineReads = 0;
      await showDashboard(
        tester,
        screen: screen,
        trigger: busyFactory(onTimelineRead: (_) async => timelineReads++),
        body: (rendered) async {
          final double alertsBottom = tester
              .getBottomLeft(find.text('Send to iPhone', skipOffstage: false))
              .dy;
          final Rect bays = tester.getRect(find.text('Session bays'));
          expect(bays.top, greaterThan(alertsBottom));
          expect(
            tester.getTopLeft(find.text('Room for more work')).dy,
            lessThan(tester.getTopLeft(find.text('Needs you').first).dy),
          );
          expect(
            tester.getTopLeft(find.text('Past 24 hours')).dy,
            greaterThan(bays.bottom),
          );
          expect(
            tester.getTopLeft(find.text('Factory')).dy,
            greaterThan(bays.bottom),
          );
          // How far back the charts reach is set where the charts are.
          expect(find.text('Month'), findsNothing);
          expect(tester.takeException(), isNull);
          await rendered.captureScrolled('dashboard_$name');

          // A read costs the Mac, so the Dashboard leaves it to the screen.
          expect(timelineReads, 0);
          await tester.ensureVisible(find.text('Session bays'));
          await rendered.settle();
          await tester.tap(find.text('Session bays'));
          await rendered.settle();
          expect(find.byType(SessionBaysScreen), findsOneWidget);
          expect(timelineReads, 1);
          tester.state<NavigatorState>(find.byType(Navigator)).pop();
          await rendered.settle();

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
            await tester.ensureVisible(find.text(grain));
            await rendered.settle();
            await tester.tap(find.text(grain));
            await rendered.settle();
          }

          expect(find.text('43 min to installed, was 1 h 35'), findsOneWidget);
          expect(
            find.text('Waiting 5, building 22, testing 9, shipping 7'),
            findsOneWidget,
          );
          expect(
            find.text('24 GB to go before new work stops'),
            findsOneWidget,
          );

          await open('Apps');
          // One chart for all apps, not one an app.
          expect(find.byType(PartsChart), findsNWidgets(4));
          expect(find.text('Workouts 1.90 s, limit 1.50 s'), findsOneWidget);
          await rendered.captureScrolled('dashboard_apps_$name');
          await tester.tap(find.text('Month'));
          await rendered.settle();
          expect(tester.takeException(), isNull);
          for (final grain in ['Mac', 'Agents', 'Factory']) {
            tester.state<NavigatorState>(find.byType(Navigator)).pop();
            await rendered.settle();
            await open(grain);
            await rendered.captureScrolled(
              'dashboard_${grain.toLowerCase()}_$name',
            );
            if (grain != 'Mac') continue;
            expect(find.text('workbench · Rest timer'), findsOneWidget);
            expect(find.text('books · release train'), findsOneWidget);
            expect(find.text('600 MB, all in use'), findsOneWidget);
            await tester.ensureVisible(find.text('2 more, 570 MB'));
            await tester.tap(find.text('2 more, 570 MB'));
            await rendered.settle();
            expect(find.textContaining('output cut off'), findsNWidgets(6));
          }
        },
      );
    });
  }

  testWidgetsAtScreenshotMoment(
    'the Mac page says what dead test runs left that is still there',
    (tester) async {
      await showDashboard(
        tester,
        trigger: busyFactory(
          testTempFiles: const TestTempFiles(
            ongoing: [],
            notYetRemovedBytes: 1200 << 20,
            deadRuns: [],
          ),
        ),
        body: (rendered) async {
          await tester.ensureVisible(find.text('Mac'));
          await rendered.settle();
          await tester.tap(find.text('Mac'));
          await rendered.settle();
          expect(find.text('No test run is going on'), findsOneWidget);
          expect(
            find.text(
              '1.2 GB left by runs that died goes when the next run begins',
            ),
            findsOneWidget,
          );
          await rendered.capture('dashboard_mac_left_phone');
        },
      );
    },
  );

  testWidgetsAtScreenshotMoment(
    'selecting a day tells its parts and opens the records behind it',
    (tester) async {
      final List<String> opened = [];
      await showDashboard(
        tester,
        trigger: busyFactory(),
        onFeedbackSelected: opened.add,
        body: (rendered) async {
          await tester.ensureVisible(find.text('Factory').last);
          await rendered.settle();
          await tester.tap(find.text('Factory').last);
          await rendered.settle();
          expect(find.textContaining('rest timer under'), findsNothing);

          final Rect chart = tester.getRect(find.byType(PartsChart).first);
          final today = Offset(chart.right - 72, chart.center.dy);
          await tester.tapAt(today);
          await rendered.settle();
          expect(find.text('Mar 18: 43 min'), findsOneWidget);
          expect(find.text('Building 22 min'), findsOneWidget);
          await rendered.capture('dashboard_factory_selected');
          await tester.tap(find.textContaining('rest timer under').first);
          expect(opened, ['lane0006-0000-0000-0000']);

          await tester.tapAt(today);
          await rendered.settle();
          expect(find.text('Mar 18: 43 min'), findsNothing);
        },
      );
    },
  );

  testWidgetsAtScreenshotMoment(
    'the first day of figures compares with nothing, and one without any says '
    'so',
    (tester) async {
      final firstDay = DashboardReport(
        readAt: screenshotMoment,
        room: report.room,
        alerts: const [],
        sessions: const [],
        series: [
          series(DashboardMeasure.messageToInstalled, [43]),
          series(DashboardMeasure.appSize, [69], subject: 'workbench'),
          series(DashboardMeasure.appSize, [45], subject: 'finances'),
          series(DashboardMeasure.appStartup, [0.05], subject: 'workbench'),
        ],
      );
      await showDashboard(
        tester,
        trigger: sampleDeployTrigger(
          projects,
          fetchDashboard: () async => firstDay,
        ),
        body: (rendered) async {
          expect(find.text('43 min to installed'), findsOneWidget);
          expect(find.text('114 MB on disk'), findsOneWidget);
          expect(find.text('no session working'), findsOneWidget);
          await tester.ensureVisible(find.text('Apps'));
          await rendered.settle();
          await rendered.capture('dashboard_first_day');
          await tester.tap(find.text('Apps'));
          await rendered.settle();
          for (final range in ['Day', 'Month', 'Week']) {
            await tester.tap(find.text(range));
            await rendered.settle();
            expect(tester.takeException(), isNull);
          }
          expect(find.text('No figures yet'), findsNWidgets(2));
          await rendered.capture('dashboard_first_day_apps');
        },
      );
    },
  );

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
}
