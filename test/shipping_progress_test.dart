import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/agents/agent_work.dart';
import 'package:workbench/deploy/deploy_checklist.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy_queue.dart';
import 'package:workbench/deploy/deploy_run_record.dart';
import 'package:workbench/factory/release_train.dart';
import 'package:workbench/feedback/feedback_status.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/feedback/shipping_progress.dart';

final _now = DateTime(2026, 12, 31, 12);

ReceivedFeedback _feedback({
  FeedbackStatus status = FeedbackStatus.shipping,
  LandedShipment? landed,
  FactorySendBack? sentBack,
}) => ReceivedFeedback(
  id: 'abcdef12-0000',
  app: 'workbench',
  message: 'Chart it',
  sentAt: _now,
  platform: 'iOS',
  status: status,
  hasScreenshot: false,
  shippedAt: sentBack == null ? _now : null,
  landed: landed,
  sentBack: sentBack,
);

/// Successful runs of [seconds] each, a fifth of it checking.
List<DeployRunRecord> _runs(
  List<int> seconds, {
  String project = 'workbench',
}) => [
  for (final (index, total) in seconds.indexed)
    DeployRunRecord(
      runId: '$project-$index',
      projectId: project,
      projectName: project,
      platform: DeployPlatform.macos,
      force: false,
      status: DeployJobStatus.succeeded,
      startedAt: _now.subtract(const Duration(days: 1)),
      finishedAt: _now.subtract(Duration(days: 1) - Duration(seconds: total)),
      stageDurations: {
        'checking': Duration(seconds: total ~/ 5),
        'building': Duration(seconds: total - total ~/ 5),
      },
    ),
];

DeployJob _job(
  String id, {
  String project = 'workbench',
  DeployJobStatus status = DeployJobStatus.waiting,
  Duration? runningFor,
  List<DeployChecklistItem> checklist = const [],
  AgentWait? hold,
}) => DeployJob(
  jobId: id,
  projectId: project,
  projectName: project,
  platform: DeployPlatform.macos,
  force: false,
  status: status,
  log: '',
  createdAt: _now,
  startedAt: runningFor == null ? null : _now.subtract(runningFor),
  checklist: checklist,
  hold: hold,
);

ShippingReading _reading({
  ReleaseTrain train = const ReleaseTrain(),
  List<DeployJob> active = const [],
  List<DeployJob> waiting = const [],
  List<DeployRunRecord> history = const [],
}) => ShippingReading(
  releaseTrain: train,
  deployQueue: DeployQueue(active: active, waiting: waiting),
  history: history,
  readAt: _now,
);

String _installLine(ShippingReading reading) => ShippingProgress.of(
  _feedback(landed: const LandedShipment(jobIds: ['mine'])),
  reading,
)!.line;

void main() {
  test('a change on the train names its check and when it lands', () {
    final progress = ShippingProgress.of(
      _feedback(),
      _reading(
        train: ReleaseTrain(
          startedAt: _now,
          riders: [
            TrainRider(
              feedbackIds: const ['abcdef12'],
              queuedAt: _now,
              isOnTrain: true,
            ),
          ],
          progress: TrainProgress(
            steps: [
              TrainStep(
                kind: 'test',
                folder: 'Flutter/workbench',
                state: TrainTestState.running,
                tests: [
                  TrainTest(
                    file: 'test/a_test.dart',
                    state: TrainTestState.running,
                    startedAt: _now.subtract(const Duration(seconds: 100)),
                  ),
                ],
              ),
            ],
            left: const SecondsRange(60, 180),
          ),
        ),
      ),
    )!;
    expect(progress.line, 'On the train · App tests · lands in 1m–3m');
    expect(progress.details, [
      'App tests · 1m 40s',
      '0 of 1 checks passed · lands in 1m–3m',
    ]);
  });

  test('a change no train has taken waits for the next one', () {
    final progress = ShippingProgress.of(
      _feedback(),
      _reading(
        train: ReleaseTrain(
          startedAt: _now,
          riders: [
            TrainRider(feedbackIds: const ['abcdef12'], queuedAt: _now),
          ],
          progress: const TrainProgress(
            steps: [],
            left: SecondsRange(120, 300),
          ),
        ),
      ),
    )!;
    expect(progress.line, 'Waiting for the next train');
    expect(progress.details, [
      'One train is running ahead of it',
      'Leaves in 2m–5m',
    ]);
  });

  test('the install time covers the deploys queued ahead', () {
    final history = [
      ..._runs([120, 120, 120, 120, 120]),
      ..._runs([60, 60, 60, 60, 60], project: 'books'),
    ];
    expect(
      _installLine(_reading(waiting: [_job('mine')], history: history)),
      'On main · waiting to install · 2m',
    );
    expect(
      _installLine(
        _reading(
          waiting: [
            _job('other', project: 'books'),
            _job('mine'),
          ],
          history: history,
        ),
      ),
      'On main · waiting to install · 3m',
    );
  });

  test('stages already finished narrow the time left', () {
    final history = _runs([100, 100, 200, 300, 300]);
    DeployJob job({required bool isChecked}) => _job(
      'mine',
      status: DeployJobStatus.running,
      runningFor: const Duration(seconds: 30),
      checklist: [
        DeployChecklistItem(
          id: 'checking',
          label: 'Check',
          status: isChecked
              ? DeployChecklistItemStatus.done
              : DeployChecklistItemStatus.active,
          startedAt: _now.subtract(const Duration(seconds: 30)),
        ),
        DeployChecklistItem(
          id: 'building',
          label: 'Build',
          status: isChecked
              ? DeployChecklistItemStatus.active
              : DeployChecklistItemStatus.pending,
          startedAt: isChecked ? _now : null,
        ),
      ],
    );
    expect(
      _installLine(_reading(active: [job(isChecked: false)], history: history)),
      'On main · installing on Mac · 1m–5m',
    );
    expect(
      _installLine(_reading(active: [job(isChecked: true)], history: history)),
      'On main · installing on Mac · 1m–4m',
    );
  });

  test('a deploy past the longest usual says so', () {
    expect(
      _installLine(
        _reading(
          active: [
            _job(
              'mine',
              status: DeployJobStatus.running,
              runningFor: const Duration(minutes: 9),
            ),
          ],
          history: _runs([100, 100, 100, 100, 100]),
        ),
      ),
      'On main · installing on Mac · taking longer than usual',
    );
  });

  test('no time with too little history, or while held', () {
    expect(
      _installLine(
        _reading(waiting: [_job('mine')], history: _runs([100, 100])),
      ),
      'On main · waiting to install',
    );
    expect(
      _installLine(
        _reading(
          waiting: [
            _job(
              'mine',
              hold: const AgentWait(
                projectName: null,
                blockers: [
                  WaitBlocker(
                    name: 'Fix sleep chart',
                    state: AgentState.working,
                  ),
                ],
              ),
            ),
          ],
          history: _runs([100, 100, 100, 100, 100]),
        ),
      ),
      'On main · Waits for “Fix sleep chart”',
    );
  });

  test('a sent back change says what failed until a session takes it', () {
    const sentBack = FactorySendBack(
      cause: 'Workbench tests failed',
      reason: 'Not shipped: ...',
    );
    expect(
      ShippingProgress.of(
        _feedback(status: FeedbackStatus.waiting, sentBack: sentBack),
        null,
      )!.line,
      'Sent back: Workbench tests failed · waiting for a session',
    );
    expect(
      ShippingProgress.of(
        _feedback(status: FeedbackStatus.working, sentBack: sentBack),
        null,
      ),
      isNull,
    );
  });

  test('without the Mac it says only what the feedback service knows', () {
    expect(
      ShippingProgress.of(_feedback(), null)!.line,
      'With the release train',
    );
    expect(
      ShippingProgress.of(
        _feedback(landed: const LandedShipment()),
        null,
      )!.line,
      'On main · installing',
    );
  });
}
