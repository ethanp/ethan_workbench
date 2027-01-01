import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy_queue.dart';
import 'package:workbench/factory/factory_pipeline.dart';
import 'package:workbench/factory/factory_report.dart';
import 'package:workbench/factory/factory_step.dart';
import 'package:workbench/factory/release_train.dart';
import 'package:workbench/feedback/design_first_step.dart';
import 'package:workbench/feedback/feedback_status.dart';
import 'package:workbench/feedback/received_feedback.dart';

/// Which station of the Factory's line a change hangs under.
void main() {
  final now = DateTime(2026, 3, 4, 12);

  ReceivedFeedback item({
    FeedbackStatus status = FeedbackStatus.working,
    bool isShipped = false,
    bool isLanded = false,
    DesignFirstStep? designFirstStep,
  }) => ReceivedFeedback(
    id: 'item0001-0000',
    app: 'books',
    message: 'Shelf sort',
    sentAt: now,
    platform: 'iOS',
    status: status,
    hasScreenshot: false,
    startedAt: now,
    baySession: status == FeedbackStatus.working && !isShipped
        ? 'session'
        : null,
    shippedAt: isShipped ? now : null,
    landed: isLanded ? const LandedShipment() : null,
    designFirstStep: designFirstStep,
  );

  FactoryStep? stepOf(
    ReceivedFeedback feedback, {
    List<TestRun> testRuns = const [],
    bool? isOnTrain,
    TrainProgress? checks,
    List<DeployJob> deploying = const [],
  }) => FactoryPipeline.from(
    feedback: [feedback],
    report: FactoryReport(
      memoryTotalGB: 16,
      swapTotalGB: 2,
      diskTotalGB: 460,
      vitalsHistory: const [],
      feedbackSessionLimit: 4,
      isPaused: false,
      holdReason: null,
      warnings: const [],
      load: 1,
      coreCount: 8,
      freeDiskGB: 80,
      gpuPercent: null,
      gpuApps: const [],
      owners: const [],
      bootedSimulators: const [],
      testRuns: testRuns,
      releaseTrain: ReleaseTrain(
        riders: [
          if (isOnTrain != null)
            TrainRider(
              feedbackIds: const ['item0001'],
              queuedAt: now,
              isOnTrain: isOnTrain,
            ),
        ],
        startedAt: isOnTrain == true ? now : null,
        progress: checks,
      ),
    ),
    queue: DeployQueue(active: deploying),
    history: const [],
    agents: const [],
    projects: const [],
    now: now,
  ).cards.single.step;

  TrainProgress checksThat(TrainTestState state) => TrainProgress(
    steps: [
      TrainStep(
        kind: 'test',
        folder: 'Flutter/books',
        state: state,
        tests: const [],
      ),
    ],
  );

  const testing = TestRun(feedbackIds: ['item0001'], isWaiting: false);
  const waitingForSlot = TestRun(feedbackIds: ['item0001'], isWaiting: true);

  test('a session implements until its test run waits for or holds a slot', () {
    expect(stepOf(item()), FactoryStep.implement);
    expect(stepOf(item(), testRuns: [waitingForSlot]), FactoryStep.waitToTest);
    expect(stepOf(item(), testRuns: [testing]), FactoryStep.test);
  });

  test('drawing designs is designing, even while it runs a test', () {
    final drawing = item(designFirstStep: DesignFirstStep.design);
    expect(stepOf(drawing, testRuns: [testing]), FactoryStep.design);
  });

  test('what waits for you stands at the step it waits in', () {
    FactoryStep? waitingAt(DesignFirstStep? designFirstStep) => stepOf(
      item(status: FeedbackStatus.review, designFirstStep: designFirstStep),
    );
    expect(waitingAt(DesignFirstStep.pick), FactoryStep.design);
    expect(waitingAt(DesignFirstStep.review), FactoryStep.test);
    expect(waitingAt(null), FactoryStep.implement);
  });

  test('a shipped change waits for, boards, rides and lands with a train', () {
    final shipped = item(isShipped: true);
    expect(stepOf(shipped), FactoryStep.waitForTrain);
    expect(stepOf(shipped, isOnTrain: false), FactoryStep.waitForTrain);
    expect(stepOf(shipped, isOnTrain: true), FactoryStep.boardTrain);
    expect(
      stepOf(
        shipped,
        isOnTrain: true,
        checks: checksThat(TrainTestState.running),
      ),
      FactoryStep.rideTrain,
    );
    expect(
      stepOf(
        shipped,
        isOnTrain: true,
        checks: checksThat(TrainTestState.passed),
      ),
      FactoryStep.landOnMain,
    );
  });

  test('a landed change deploys while its app has a deploy, then resolves', () {
    final landed = item(isShipped: true, isLanded: true);
    final deploy = DeployJob(
      jobId: 'job',
      projectId: 'books',
      projectName: 'books',
      platform: DeployPlatform.ios,
      force: false,
      status: DeployJobStatus.running,
      log: '',
      createdAt: now,
    );
    expect(stepOf(landed, deploying: [deploy]), FactoryStep.deployAndInstall);
    expect(stepOf(landed), FactoryStep.resolve);
  });
}
