import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy_queue.dart';
import 'package:workbench/deploy/deploy_run_record.dart';
import 'package:workbench/factory/change_forecast.dart';
import 'package:workbench/factory/factory_pipeline.dart';
import 'package:workbench/factory/factory_report.dart';
import 'package:workbench/factory/release_train.dart';
import 'package:workbench/feedback/feedback_status.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/projects/workbench_project.dart';

/// When the Factory says what waits for a session will be resolved. A session
/// usually ships 20m after it starts, a train takes 3m, and a deploy 4m for
/// quick and 30m for slow.
void main() {
  final now = DateTime(2026, 3, 4, 12);
  DateTime ago(int minutes) => now.subtract(Duration(minutes: minutes));
  DateTime after(int minutes) => now.add(Duration(minutes: minutes));

  ReceivedFeedback item(
    String id, {
    String app = 'quick',
    FeedbackStatus status = FeedbackStatus.waiting,
    int? turn,
    int? startedMinutesAgo,
    DateTime? shippedAt,
    DateTime? resolvedAt,
  }) => ReceivedFeedback(
    id: id,
    app: app,
    message: id,
    sentAt: ago(500),
    platform: 'iOS',
    status: status,
    hasScreenshot: false,
    queuePosition: turn,
    startedAt: startedMinutesAgo == null ? null : ago(startedMinutesAgo),
    baySession: status == FeedbackStatus.working ? 'session-$id' : null,
    shippedAt: shippedAt,
    resolvedAt: resolvedAt,
  );

  final resolved = item(
    'done',
    status: FeedbackStatus.resolved,
    startedMinutesAgo: 100,
    shippedAt: ago(80),
    resolvedAt: ago(70),
  );

  ReceivedFeedback atWork(String id, int minutesAgo) =>
      item(id, status: FeedbackStatus.working, startedMinutesAgo: minutesAgo);

  FactoryPipeline pipelineOf(
    List<ReceivedFeedback> inFlight, {
    int bays = 2,
    bool isPaused = false,
    String? holdReason,
    List<ChangeForecast> changeForecasts = const [],
    List<DeployJob> deploying = const [],
  }) => FactoryPipeline.from(
    feedback: [resolved, ...inFlight],
    report: FactoryReport(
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
      feedbackSessionLimit: bays,
      isPaused: isPaused,
      holdReason: holdReason,
      warnings: const [],
      load: 1,
      coreCount: 8,
      freeDiskGB: 80,
      gpuPercent: null,
      gpuApps: const [],
      owners: const [],
      bootedSimulators: const [],
      releaseTrain: const ReleaseTrain(usual: Duration(minutes: 3)),
      changeForecasts: changeForecasts,
    ),
    queue: DeployQueue(active: deploying),
    history: [
      for (final (app, minutes) in [('quick', 4), ('slow', 30)])
        DeployRunRecord(
          runId: app,
          projectId: app,
          projectName: app,
          platform: DeployPlatform.ios,
          force: false,
          status: DeployJobStatus.succeeded,
          startedAt: ago(600),
          finishedAt: ago(600 - minutes),
        ),
    ],
    agents: const [],
    projects: [
      for (final app in ['quick', 'slow'])
        WorkbenchProject(
          projectId: app,
          name: app,
          path: '/code/$app',
          platforms: const {DeployPlatform.ios},
        ),
    ],
    now: now,
  );

  Map<String, DateTime?> waitingOf(FactoryPipeline pipeline) => {
    for (final card in pipeline.cardsAt(PipelineStage.waiting))
      card.titles.single: card.resolvedBy,
  };

  List<(String, DateTime?)> inColumnOrder(FactoryPipeline pipeline) => [
    for (final MapEntry(:key, :value) in waitingOf(pipeline).entries)
      (key, value),
  ];

  test('more items than bays take turns, listed in queue order', () {
    final pipeline = pipelineOf([
      item('third', turn: 2),
      item('first', turn: 0),
      item('fifth', turn: 4),
      item('second', turn: 1),
      item('fourth', turn: 3),
    ]);

    // Two bays free now, again in 20m and in 40m; each then has 3m and 4m.
    expect(inColumnOrder(pipeline), [
      ('first', after(27)),
      ('second', after(27)),
      ('third', after(47)),
      ('fourth', after(47)),
      ('fifth', after(67)),
    ]);
  });

  test('a busy bay frees a usual session after it started, and one running '
      'long frees no sooner than now', () {
    final pipeline = pipelineOf([
      atWork('long', 45),
      atWork('fresh', 5),
      item('first', turn: 0),
      item('second', turn: 1),
    ]);

    expect(inColumnOrder(pipeline), [
      ('first', after(27)),
      ('second', after(42)),
    ]);
  });

  test('with fewer items than free bays each starts now', () {
    final pipeline = pipelineOf(bays: 3, [
      item('first', turn: 0),
      item('second', turn: 1),
    ]);

    expect(waitingOf(pipeline).values, [after(27), after(27)]);
    expect(pipeline.holdupAt(PipelineStage.waiting), isNull);
  });

  test('more sessions at work than bays open a bay only below the limit', () {
    final pipeline = pipelineOf(bays: 1, [
      atWork('older', 15),
      atWork('newer', 5),
      item('first', turn: 0),
    ]);

    expect(waitingOf(pipeline)['first'], after(15 + 27));
  });

  test('none is resolved sooner than one ahead of it', () {
    final pipeline = pipelineOf([
      item('slow deploy', app: 'slow', turn: 0),
      item('quick deploy', turn: 1),
    ]);

    expect(inColumnOrder(pipeline), [
      ('slow deploy', after(53)),
      ('quick deploy', after(53)),
    ]);
  });

  test('blocked items show no time and follow what has a turn', () {
    final pipeline = pipelineOf([
      item('blocked', status: FeedbackStatus.blocked),
      item('held by the queue', status: FeedbackStatus.blocked, turn: 0),
      item('in line', turn: 1),
    ]);

    expect(inColumnOrder(pipeline), [
      ('held by the queue', null),
      ('in line', after(27)),
      ('blocked', null),
    ]);
  });

  test('closed intake and a full disk give no time', () {
    final waiting = [item('first', turn: 0)];

    expect(waitingOf(pipelineOf(waiting, isPaused: true))['first'], isNull);
    expect(waitingOf(pipelineOf(waiting, holdReason: 'Disk'))['first'], isNull);
  });

  /// What item [id]'s copy holds: a train of [trainMinutes], and a change that
  /// is built into the app or not.
  ChangeForecast forecast(
    String id, {
    required int trainMinutes,
    required bool isTouched,
    int serverMinutes = 0,
  }) => ChangeForecast(
    feedbackIds: [id],
    train: Duration(minutes: trainMinutes),
    server: Duration(minutes: serverMinutes),
    deploys: [
      ForecastDeploy(
        projectId: 'slow',
        platform: DeployPlatform.ios,
        build: isTouched ? ForecastBuild.ofChange : ForecastBuild.skipped,
      ),
    ],
  );

  group('an item at work, 5m into a usual 20m session,', () {
    final working = item(
      'mine',
      app: 'slow',
      status: FeedbackStatus.working,
      startedMinutesAgo: 5,
    );

    DateTime? resolvedBy(
      List<ChangeForecast> changeForecasts, {
      List<DeployJob> deploying = const [],
    }) => pipelineOf(
      [working],
      changeForecasts: changeForecasts,
      deploying: deploying,
    ).cardsAt(PipelineStage.working).single.resolvedBy;

    test('takes what items usually do until its copy changes', () {
      // 3m of train and a 30m build from now, past its usual 30m in all.
      expect(resolvedBy(const []), after(33));
    });

    test('is charged no checks or builds for a docs-only change', () {
      expect(
        resolvedBy([forecast('mine', trainMinutes: 1, isTouched: false)]),
        after(15 + 1),
      );
    });

    test('is charged the build once code joins the docs', () {
      expect(
        resolvedBy([forecast('mine', trainMinutes: 8, isTouched: true)]),
        after(15 + 8 + 30),
      );
    });

    test('adds its server steps', () {
      expect(
        resolvedBy([
          forecast('mine', trainMinutes: 1, isTouched: false, serverMinutes: 2),
        ]),
        after(15 + 1 + 2),
      );
    });

    test('waits its turn in the deploy queue with nothing to build', () {
      expect(
        resolvedBy(
          [forecast('mine', trainMinutes: 1, isTouched: false)],
          deploying: [
            DeployJob(
              jobId: 'job',
              projectId: 'slow',
              projectName: 'slow',
              platform: DeployPlatform.ios,
              force: false,
              status: DeployJobStatus.running,
              log: '',
              createdAt: now,
              startedAt: now,
            ),
          ],
        ),
        after(30),
      );
    });
  });

  test('a waiting item with work in its copy is timed by it', () {
    final pipeline = pipelineOf(
      [item('again', app: 'slow', turn: 0)],
      changeForecasts: [forecast('again', trainMinutes: 1, isTouched: false)],
    );

    expect(waitingOf(pipeline)['again'], after(20 + 1));
  });
}
