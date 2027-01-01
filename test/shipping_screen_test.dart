import 'package:ethan_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy_queue.dart';
import 'package:workbench/deploy/deploy_run_record.dart';
import 'package:workbench/factory/factory_report.dart';
import 'package:workbench/factory/release_train.dart';
import 'package:workbench/feedback/feedback_detail.dart';
import 'package:workbench/feedback/feedback_page_opener.dart';
import 'package:workbench/feedback/feedback_screen.dart';
import 'package:workbench/feedback/feedback_status.dart';
import 'package:workbench/feedback/live_train.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/feedback/received_feedback_feed.dart';
import 'package:workbench/finishing/shipped_change.dart';

import 'support/feedback_service_sample.dart';
import 'support/projects_screen_sample.dart';

/// Feedback the factory has, or sent back, on the phone and on the Mac.
void main() {
  // Dated from the moment the screens are drawn at: the real time when this
  // file loads is minutes old by the time a bundle gets to its tests.
  final DateTime now = screenshotMoment;

  ReceivedFeedback feedback(
    String id,
    String message, {
    FeedbackStatus status = FeedbackStatus.shipping,
    LandedShipment? landed,
    FactorySendBack? sentBack,
  }) => ReceivedFeedback(
    id: id,
    app: 'workbench',
    message: message,
    summary: message,
    sentAt: now.subtract(const Duration(hours: 1)),
    platform: 'iOS 430x932',
    status: status,
    hasScreenshot: false,
    startedAt: now.subtract(const Duration(minutes: 40)),
    shippedAt: sentBack == null
        ? now.subtract(const Duration(minutes: 6))
        : null,
    landed: landed,
    sentBack: sentBack,
  );

  final received = [
    feedback(
      'eeeeeeee',
      'Keep deploys pending while paused',
      landed: const LandedShipment(
        notQueued: [
          UnqueuedDeploy(appId: 'workbench', platform: DeployPlatform.macos),
          UnqueuedDeploy(appId: 'workbench', platform: DeployPlatform.ios),
        ],
      ),
    ),
    feedback('aaaaaaaa', 'Utilization should be a line chart'),
    feedback('bbbbbbbb', 'Port the rest from Node to Dart'),
    feedback(
      'cccccccc',
      'Show what each test file took',
      landed: const LandedShipment(jobIds: ['mac', 'phone']),
    ),
    feedback(
      'dddddddd',
      'Name the finisher and ship ids alike',
      status: FeedbackStatus.waiting,
      sentBack: const FactorySendBack(
        cause: 'Workbench tests failed',
        reason: 'Not shipped: test Flutter/workbench fails.',
      ),
    ),
  ];

  DeployJob job(String id, DeployPlatform platform, DeployJobStatus status) =>
      DeployJob(
        jobId: id,
        projectId: 'workbench',
        projectName: 'workbench',
        platform: platform,
        force: false,
        status: status,
        log: '',
        createdAt: now,
        startedAt: status.isWaiting ? null : now,
      );

  final history = [
    for (var index = 0; index < 6; index++)
      DeployRunRecord(
        runId: 'past-$index',
        projectId: 'workbench',
        projectName: 'workbench',
        platform: DeployPlatform.ios,
        force: false,
        status: DeployJobStatus.succeeded,
        startedAt: now.subtract(const Duration(days: 1)),
        finishedAt: now.subtract(Duration(days: 1, seconds: -200 - index * 30)),
      ),
    DeployRunRecord(
      runId: 'mac',
      projectId: 'workbench',
      projectName: 'workbench',
      platform: DeployPlatform.macos,
      force: false,
      status: DeployJobStatus.succeeded,
      startedAt: now,
      finishedAt: now,
    ),
  ];

  final train = ReleaseTrain(
    startedAt: now,
    riders: [
      TrainRider(
        feedbackIds: const ['aaaaaaaa'],
        queuedAt: now,
        isOnTrain: true,
      ),
      TrainRider(feedbackIds: const ['bbbbbbbb'], queuedAt: now),
    ],
    progress: TrainProgress(
      steps: [
        const TrainStep(
          kind: 'analyze',
          folder: 'Flutter/workbench',
          state: TrainTestState.passed,
          tests: [TrainTest(file: 'analyze', state: TrainTestState.passed)],
        ),
        TrainStep(
          kind: 'build-macos',
          folder: 'Flutter/workbench',
          state: TrainTestState.running,
          tests: [
            TrainTest(
              file: 'build',
              state: TrainTestState.running,
              startedAt: now.subtract(const Duration(seconds: 100)),
            ),
          ],
        ),
      ],
      left: const SecondsRange(60, 180),
    ),
  );

  for (final (name, screen) in [
    ('phone', EScreenFixture.ethansIphone),
    ('mac', EScreenFixture.macWindow(width: 1280, height: 800)),
  ]) {
    testWidgetsAtScreenshotMoment(
      'shipped feedback says where it is, on the $name',
      (tester) async {
        await ERenderedScreen.show(
          tester,
          screen: screen,
          home: FeedbackScreen(
            feed: ReceivedFeedbackFeed(
              sampleFeedbackService(received: received),
            ),
            trigger: sampleDeployTrigger(
              const [],
              deployHistory: history,
              deployQueue: DeployQueue(
                active: [
                  job('phone', DeployPlatform.ios, DeployJobStatus.running),
                ],
              ),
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
                releaseTrain: train,
              ),
            ),
          ),
          body: (rendered) async {
            expect(
              find.text('On the train · Workbench Mac build · lands in 1m–3m'),
              findsWidgets,
            );
            expect(find.text('Waiting for the next train'), findsOneWidget);
            expect(
              find.textContaining('On main · installing on iPhone · '),
              findsWidgets,
            );
            expect(
              find.text(
                'Sent back: Workbench tests failed · waiting for a session',
              ),
              findsOneWidget,
            );
            expect(
              find.text('On main · install held by the factory'),
              findsWidgets,
            );
            await rendered.capture('shipping_list_$name');
            await tester.tap(
              find.text('Keep deploys pending while paused').first,
            );
            await rendered.settle();
            expect(
              find.textContaining('workbench on Mac, workbench on iPhone'),
              findsOneWidget,
            );
            await rendered.capture('shipping_item_held_$name');
            if (name == 'phone') {
              await tester.pageBack();
              await rendered.settle();
            }
            await tester.tap(find.text('Show what each test file took').first);
            await rendered.settle();
            expect(find.textContaining('Mac installed'), findsOneWidget);
            await rendered.capture('shipping_item_installing_$name');
            if (name == 'phone') {
              await tester.pageBack();
              await rendered.settle();
            }
            await tester.tap(
              find.text('Utilization should be a line chart').first,
            );
            await rendered.settle();
            expect(
              find.text('1 of 2 checks passed · lands in 1m–3m'),
              findsOneWidget,
            );
            expect(find.byType(LiveTrain), findsOneWidget);
            expect(find.textContaining('on the train'), findsOneWidget);
            await rendered.capture('shipping_item_checks_$name');
            await tester.tap(find.text('Release train ›'));
            await rendered.settle();
            expect(find.text('Release train'), findsOneWidget);
            await tester.pageBack();
            await rendered.settle();
            if (name == 'phone') {
              await tester.pageBack();
              await rendered.settle();
            }
            await tester.tap(
              find.text('Port the rest from Node to Dart').first,
            );
            await rendered.settle();
            expect(find.text('6 min waiting for the train'), findsOneWidget);
            await rendered.capture('shipping_item_waiting_$name');
          },
        );
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgetsAtScreenshotMoment(
    'another tab opens an item as a page over itself',
    (tester) async {
      final opener = FeedbackPageOpener();
      await ERenderedScreen.show(
        tester,
        // Wide enough that a press on the list would show it beside the list.
        screen: EScreenFixture.macWindow(width: 1280, height: 800),
        home: FeedbackScreen(
          feed: ReceivedFeedbackFeed(sampleFeedbackService(received: received)),
          trigger: sampleDeployTrigger(const []),
          pageOpener: opener,
        ),
        body: (rendered) async {
          opener.openPage('cccccccc');
          await rendered.settle();
          expect(
            tester
                .widget<FeedbackDetail>(find.byType(FeedbackDetail).last)
                .feedback
                .id,
            'cccccccc',
          );
          await rendered.capture('item_page_from_factory_mac');
        },
      );
    },
  );
}
