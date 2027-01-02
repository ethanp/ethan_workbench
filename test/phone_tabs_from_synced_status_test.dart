import 'package:ethan_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy_queue.dart';
import 'package:workbench/deploy/deploy_run_record.dart';
import 'package:workbench/feedback/feedback_status.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/mac_status/mac_status_kind.dart';
import 'package:workbench/projects/workbench_project.dart';

import 'support/phone_app_sample.dart';
import 'support/projects_screen_sample.dart';
import 'support/synced_workbench_data_sample.dart';

const _tabs = ['Actions', 'Agents', 'Feedback', 'Factory', 'Dashboard'];

/// All that the phone may ask the Mac for: to publish, and what is not synced.
final _mayBeAsked = RegExp(
  r'^(POST /status/refresh|GET /dashboard|GET /factory|GET /factory/timeline'
  r'|POST /repos/line-age/measure|GET /runs/events|GET /jobs/events|GET /jobs/job-finances-ios)$',
);

/// Written with `--update-goldens` and never compared.
Future<void> _updateScreenshot(String name) async {
  if (!autoUpdateGoldenFiles) return;
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('../screenshots/$name.png'),
  );
}

void main() {
  late List<WorkbenchProject> projects;

  setUp(() async {
    final checkouts = await SampleCheckouts.create();
    addTearDown(checkouts.delete);
    projects = checkouts.projects;
  });

  List<ReceivedFeedback> feedback() => [
    ReceivedFeedback(
      id: 'covers01',
      app: 'books',
      message: 'Bigger covers',
      sentAt: screenshotMoment.subtract(const Duration(minutes: 40)),
      platform: 'iOS 430x932',
      status: FeedbackStatus.working,
      hasScreenshot: false,
    ),
  ];

  for (final reach in SampleReach.values) {
    testWidgetsAtScreenshotMoment('every tab opens from the synced status: '
        '${reach.name}', (tester) async {
      final app = SamplePhoneApp(
        synced: SamplePhoneApp.busyMac(projects),
        feedback: feedback(),
        reach: reach,
        lastHeardAt: screenshotMoment.subtract(const Duration(minutes: 20)),
      );
      if (reach == SampleReach.noNetwork) app.synced.setConnected(false);
      await app.show(
        tester,
        body: (rendered) async {
          for (final tab in _tabs) {
            await SamplePhoneApp.selectTab(tester, tab);
            await rendered.settle();
            expect(tester.takeException(), isNull, reason: tab);
            expect(
              find.textContaining('As of 1:40 PM.'),
              reach == SampleReach.connected ? findsNothing : findsOneWidget,
              reason: '$tab says how old it is once, and only then',
            );
            await rendered.captureScrolled(
              '${tab.toLowerCase()}_${reach.name}',
            );
            if (tab == 'Factory' && reach == SampleReach.macAway) {
              await _updateScreenshot('phone-factory-mac-away');
            }
          }
          await SamplePhoneApp.selectTab(tester, 'Actions');
          expect(find.text('books'), findsWidgets);
          await SamplePhoneApp.selectTab(tester, 'Agents');
          expect(
            find.text(
              reach == SampleReach.connected
                  ? '1 agent working'
                  : '1 agent was working',
            ),
            findsOneWidget,
          );
        },
      );
      expect(
        app.askedPaths.where((asked) => !_mayBeAsked.hasMatch(asked)),
        isEmpty,
        reason: 'status comes from the synced database alone',
      );
      await SamplePhoneApp.close(tester);
    });
  }

  testWidgetsAtScreenshotMoment(
    'a deploy running when the Mac went away reads as last known, and what '
    'needs the Mac says why it cannot',
    (tester) async {
      final app = SamplePhoneApp(synced: SamplePhoneApp.busyMac(projects));
      const whyNot = 'The MacBook is asleep or offline.';
      await app.show(
        tester,
        body: (rendered) async {
          expect(find.byTooltip(RegExp('^Deploy to iPhone · ')), findsWidgets);
          await SamplePhoneApp.selectTab(tester, 'Factory');
          final Finder deployQueueLink = find.textContaining('Deploy queue');
          await tester.ensureVisible(deployQueueLink);
          await rendered.settle();
          await tester.tap(deployQueueLink);
          await rendered.settle();
          await rendered.capture('deploys_connected');
          expect(find.text('Was deploying'), findsNothing);

          app.reach = SampleReach.macAway;
          // By when the phone has asked again for the queue on screen.
          await tester.pump(const Duration(seconds: 16));
          await rendered.settle();
          await rendered.capture('deploys_macAway');
          await _updateScreenshot('phone-deploys-mac-away');
          expect(find.text('Was deploying'), findsOneWidget);
          expect(find.text('When last seen'), findsOneWidget);
          expect(find.textContaining('left'), findsNothing);

          final int askedBefore = app.askedPaths.length;
          await tester.tap(
            find.byTooltip('Remove from queue').first,
            warnIfMissed: false,
          );
          await tester.pump();
          expect(
            find.descendant(
              of: find.byType(SnackBar),
              matching: find.textContaining(whyNot),
            ),
            findsOneWidget,
          );
          expect(app.askedPaths, hasLength(askedBefore));

          await tester.tap(find.text('finances').first);
          await rendered.settle();
          await rendered.capture('job_macAway');
          expect(find.text('Was deploying'), findsOneWidget);
          await tester.pageBack();
          await rendered.settle();

          app.synced.record(
            DeployRunRecord(
              runId: 'job-finances-ios',
              projectId: 'finances',
              projectName: 'finances',
              platform: DeployPlatform.ios,
              force: false,
              status: DeployJobStatus.succeeded,
              startedAt: screenshotMoment,
              finishedAt: screenshotMoment,
            ),
          );
          app.synced.publish(
            MacStatusKind.deployQueue,
            const DeployQueue(waiting: []).toJson(),
          );
          app.reach = SampleReach.connected;
          await tester.pump(const Duration(seconds: 10));
          await rendered.settle();
          expect(find.textContaining(whyNot), findsNothing);
          expect(find.text('Was deploying'), findsNothing);
        },
      );
      await SamplePhoneApp.close(tester);
    },
  );

  testWidgetsAtScreenshotMoment(
    'plans, slow checks, source, runs and backups open with the Mac away',
    (tester) async {
      final app = SamplePhoneApp(
        synced: SamplePhoneApp.busyMac(projects),
        reach: SampleReach.macAway,
      );
      await app.show(
        tester,
        body: (rendered) async {
          for (final verb in ['Source', 'Backups', 'Run']) {
            await tester.tap(find.text(verb).first);
            await rendered.settle();
            await rendered.capture('${verb.toLowerCase()}_macAway');
            expect(tester.takeException(), isNull);
          }
          expect(find.text('Up?'), findsOneWidget);
          await tester.tap(find.text('Up?'));
          await rendered.settle();
          await rendered.capture('local_run_macAway');
          expect(find.textContaining('log is on the Mac'), findsOneWidget);
          await tester.pageBack();
          await rendered.settle();

          await SamplePhoneApp.selectTab(tester, 'Agents');
          await tester.tap(find.text('Slow checks'));
          await rendered.settle();
          await rendered.capture('slow_checks_macAway');
          expect(find.textContaining('shelf_test'), findsOneWidget);
          await tester.tap(find.text('Agents').first);
          await rendered.settle();
          await tester.tap(find.text('Plans'));
          await rendered.settle();
          await tester.tap(find.text('Shelves by mood'));
          await rendered.settle();
          await rendered.capture('plans_macAway');
          expect(find.text('Was in progress'), findsWidgets);
          expect(find.textContaining('As of 1:40 PM.'), findsOneWidget);
        },
      );
      await SamplePhoneApp.close(tester);
    },
  );

  testWidgetsAtScreenshotMoment(
    'the first launch says it is syncing, then shows what came down',
    (tester) async {
      final app = SamplePhoneApp(synced: SampleSyncedData(hasSynced: false));
      await app.show(
        tester,
        body: (rendered) async {
          for (final tab in ['Actions', 'Agents', 'Factory']) {
            await SamplePhoneApp.selectTab(tester, tab);
            await rendered.settle();
            expect(
              find.textContaining('Syncing for the first time'),
              findsOneWidget,
              reason: tab,
            );
            await rendered.capture('${tab.toLowerCase()}_first_launch');
          }
          app.synced.syncFirst(SamplePhoneApp.busyMac(projects));
          await rendered.settle();
          expect(find.textContaining('Syncing'), findsNothing);
          await SamplePhoneApp.selectTab(tester, 'Agents');
          await rendered.settle();
          expect(find.textContaining('Syncing'), findsNothing);
          expect(find.text('Sort the shelf by author'), findsOneWidget);
        },
      );
      await SamplePhoneApp.close(tester);
    },
  );
}
