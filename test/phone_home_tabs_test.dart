import 'dart:convert';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workbench/dashboard/dashboard_alerts.dart';
import 'package:workbench/dashboard/dashboard_report.dart';
import 'package:workbench/agents/agent_work.dart';
import 'package:workbench/backups/backup_report.dart';
import 'package:workbench/backups/sync_database_backup.dart';
import 'package:workbench/build/build_requester.dart';
import 'package:workbench/deploy/deploy_failure.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy_queue.dart';
import 'package:workbench/deploy/deploy_run_record.dart';
import 'package:workbench/feedback/feedback_screen.dart';
import 'package:workbench/feedback/feedback_status.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/phone/deploy_http_client.dart';
import 'package:workbench/phone/phone_home.dart';
import 'package:workbench/phone/phone_session.dart';
import 'package:workbench/projects/projects_screen.dart';

import 'support/feedback_service_sample.dart';
import 'support/projects_screen_sample.dart';

/// The signed-in phone app's tab bar against a Mac server's answers.
void main() {
  setUpAll(
    autoUpdateGoldenFiles
        ? ETheme.loadAssetsForWidgetTests
        : ETheme.loadFontsForWidgetTests,
  );

  DeployRunRecord failedDeploy() {
    final DateTime startedAt = screenshotMoment.subtract(
      const Duration(minutes: 5),
    );
    return DeployRunRecord(
      runId: 'run-health-ios',
      projectId: 'health',
      projectName: 'health',
      platform: DeployPlatform.ios,
      force: false,
      status: DeployJobStatus.failed,
      startedAt: startedAt,
      finishedAt: startedAt.add(const Duration(minutes: 1)),
      failure: const DeployFailure(
        step: DeployFailureStep.install,
        reason: 'No physical iPhone connected',
      ),
    );
  }

  Future<void> openPhoneHome(
    WidgetTester tester, {
    DeployJob? ongoing,
    DeployQueue queue = const DeployQueue(waiting: []),
    List<DeployRunRecord> history = const [],
    BackupReport backupReport = const BackupReport(apps: []),
    List<ReceivedFeedback> receivedFeedback = const [],
  }) async {
    EScreenFixture.ethansIphone.apply(tester);
    tester.view.padding = const FakeViewPadding(top: 59 * 3, bottom: 34 * 3);
    SharedPreferences.setMockInitialValues({
      'deploy_server_password': 'password',
    });
    final Map<String, Object?> answerByPath = {
      '/projects': {'projects': <Object>[]},
      '/jobs/active': ongoing?.toJson(),
      '/deploy/queue': queue.toJson(),
      '/jobs/history': {
        'runs': [for (final run in history) run.toJson()],
      },
      '/runs': {'runs': <Object>[]},
      '/factory': {
        'isPaused': false,
        'warnings': <String>[],
        'load': 1,
        'vitalsHistory': [
          {
            'at': 0,
            'load': 1,
            'memoryUsedGB': 8,
            'swapUsedGB': 0,
            'freeDiskGB': 100,
          },
        ],
        'memoryTotalGB': 16,
        'swapTotalGB': 2,
        'diskTotalGB': 460,
        'power': <String, Object?>{},
        'coreCount': 8,
        'freeDiskGB': 100,
        'gpu': {'devicePercent': 0, 'apps': <Object>[]},
        'owners': <Object>[],
        'simulators': <Object>[],
        'releaseTrain': {'riders': <Object>[]},
        'testRuns': <Object>[],
        'limits': {'workingFeedbackSessions': 4, 'testRunsAtOnce': 2},
      },
      '/backups': backupReport.toJson(),
      '/agents': const OpenAgents(agents: []).toJson(),
      '/dashboard': DashboardReport(
        readAt: screenshotMoment,
        alerts: DashboardCircumstances(
          now: screenshotMoment,
          deploys: history,
        ).alerts,
        series: const [],
        sessions: const [],
      ).toJson(),
    };
    final session = PhoneSession(
      serverClient: DeployServerClient(
        requestedBy: BuildRequester.iphoneApp,
        baseUrl: 'http://mac.test',
        httpClient: MockClient((request) async {
          final Object? answer = answerByPath[request.url.path];
          return answer == null
              ? http.Response('{}', 404)
              : http.Response.bytes(utf8.encode(jsonEncode(answer)), 200);
        }),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ETheme.material3Dark,
        debugShowCheckedModeBanner: false,
        home: PhoneHome(
          session: session,
          feedbackService: sampleFeedbackService(received: receivedFeedback),
        ),
      ),
    );
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Ends the screen's polling and lets the reconnect loops run out.
  Future<void> closePhoneHome(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  }

  Finder inTabBar(Finder matching) =>
      find.descendant(of: find.byType(ETabBar), matching: matching);

  Color badgeColor(WidgetTester tester, String count) => tester
      .widget<Badge>(
        find.ancestor(
          of: inTabBar(find.text(count)),
          matching: find.byType(Badge),
        ),
      )
      .backgroundColor!;

  testWidgetsAtScreenshotMoment(
    'the Factory tab counts ongoing and waiting deploys',
    (tester) async {
      await openPhoneHome(
        tester,
        ongoing: SampleFleetActivity.ongoingDeploy(),
        queue: SampleFleetActivity.deployQueue(),
      );
      expect(badgeColor(tester, '2'), EColors.accent);
      await closePhoneHome(tester);
    },
    tags: 'smoke',
  );

  testWidgetsAtScreenshotMoment(
    'a failed deploy is counted on the Dashboard tab, whose alert '
    'opens the deploys',
    (tester) async {
      await openPhoneHome(
        tester,
        ongoing: SampleFleetActivity.ongoingDeploy(),
        queue: SampleFleetActivity.deployQueue(),
        history: [failedDeploy()],
      );
      expect(tester.takeException(), isNull);
      expect(badgeColor(tester, '1'), EColors.danger);

      expect(inTabBar(find.text('Deploys')), findsNothing);
      await tester.tap(inTabBar(find.text('Dashboard')));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('health iOS install'));
      for (var frame = 0; frame < 10; frame++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Cancel deploy'), findsOneWidget);
      expect(find.text('Install again'), findsOneWidget);
      // Written with `--update-goldens` and never compared.
      if (autoUpdateGoldenFiles) {
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../screenshots/phone-tabs-deploys.png'),
        );
      }
      await closePhoneHome(tester);
    },
  );

  testWidgetsAtScreenshotMoment('only the selected tab animates', (
    tester,
  ) async {
    await openPhoneHome(tester);
    bool animates(Type screen) => TickerMode.valuesOf(
      tester.element(find.byType(screen, skipOffstage: false)),
    ).enabled;
    expect(animates(ProjectsScreen), isTrue);
    expect(animates(FeedbackScreen), isFalse);

    await tester.tap(inTabBar(find.text('Feedback')));
    await tester.pump();
    expect(animates(ProjectsScreen), isFalse);
    expect(animates(FeedbackScreen), isTrue);
    await closePhoneHome(tester);
  });

  testWidgetsAtScreenshotMoment('the Actions tab counts backup problems', (
    tester,
  ) async {
    await openPhoneHome(
      tester,
      backupReport: const BackupReport(
        apps: [
          AppBackup(
            database: SyncDatabaseBackup(databaseName: 'books'),
            tables: [],
          ),
        ],
      ),
    );
    expect(badgeColor(tester, '1'), EColors.danger);
    expect(inTabBar(find.text('Backups')), findsNothing);
    await closePhoneHome(tester);
  });

  testWidgetsAtScreenshotMoment('the Feedback tab counts feedback left to do', (
    tester,
  ) async {
    await openPhoneHome(
      tester,
      receivedFeedback: [
        ReceivedFeedback(
          id: 'one',
          app: 'books',
          message: 'Bigger covers',
          sentAt: screenshotMoment,
          platform: 'iOS 430x932',
          status: FeedbackStatus.waiting,
          hasScreenshot: false,
        ),
      ],
    );
    expect(badgeColor(tester, '1'), EColors.accent);
    await tester.tap(inTabBar(find.text('Feedback')));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Bigger covers'), findsOneWidget);
    await closePhoneHome(tester);
  });

  testWidgetsAtScreenshotMoment(
    'nothing queued and nothing failed shows no counts',
    (tester) async {
      await openPhoneHome(tester);
      expect(inTabBar(find.text('Factory')), findsOneWidget);
      expect(inTabBar(find.byType(Badge)), findsNothing);
      await closePhoneHome(tester);
    },
  );
}
