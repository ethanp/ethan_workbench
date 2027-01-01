import 'package:ethan_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/dashboard/dashboard_feed.dart';
import 'package:workbench/dashboard/dashboard_report.dart';
import 'package:workbench/dashboard/dashboard_screen.dart';
import 'package:workbench/feedback/received_feedback_feed.dart';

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

  for (final (name, screen) in [
    ('phone', EScreenFixture.ethansIphone),
    ('narrow', EScreenFixture.macWindow(width: 760, height: 700)),
    ('wide', EScreenFixture.macWindow(width: 1400, height: 800)),
  ]) {
    testWidgetsAtScreenshotMoment('alerts, then each grain, on the $name', (
      tester,
    ) async {
      final trigger = sampleDeployTrigger(
        const [],
        fetchDashboard: () async => report,
      );
      final feedbackService = sampleFeedbackService(received: const []);
      final dashboard = DashboardFeed(
        trigger: trigger,
        homeServer: feedbackService,
      );
      await ERenderedScreen.show(
        tester,
        screen: screen,
        home: DashboardScreen(
          dashboard: dashboard,
          trigger: trigger,
          feedback: ReceivedFeedbackFeed(feedbackService),
          onFeedbackSelected: (_) {},
        ),
        body: (rendered) async {
          expect(find.text('2 alerts'), findsOneWidget);
          await rendered.capture('dashboard_$name');

          await tester.tap(find.text('Apps'));
          await rendered.settle();
          expect(find.text('Workouts'), findsOneWidget);
          await rendered.capture('dashboard_apps_$name');
          for (final grain in ['Mac', 'Agents']) {
            tester.state<NavigatorState>(find.byType(Navigator)).pop();
            await rendered.settle();
            await tester.tap(find.text(grain));
            await rendered.settle();
            await rendered.capture('dashboard_${grain.toLowerCase()}_$name');
          }
        },
      );
      dashboard.dispose();
    });
  }
}
