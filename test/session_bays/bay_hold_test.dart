import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/agents/agent_work.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy_queue.dart';
import 'package:workbench/session_bays/bay_hold.dart';

DeployJob job(String app, {AgentWait? hold}) => DeployJob(
  jobId: 'job-$app',
  projectId: app,
  projectName: app,
  platform: DeployPlatform.ios,
  force: false,
  status: DeployJobStatus.waiting,
  log: '',
  createdAt: DateTime(2026),
  hold: hold,
);

List<String> heldFor(DeployQueue queue, {bool isTrainRunning = false}) => [
  for (final hold in BayHold.whileShipping(
    isTrainRunning: isTrainRunning,
    deployingProjectName: queue.deployingProjectName,
  ))
    hold.heldFor,
];

void main() {
  test('a running train and a busy deploy queue keep a bay each', () {
    expect(heldFor(const DeployQueue()), isEmpty);
    expect(heldFor(const DeployQueue(), isTrainRunning: true), [
      'the release train',
    ]);
    expect(
      heldFor(
        DeployQueue(active: [job('books')], waiting: [job('health')]),
        isTrainRunning: true,
      ),
      ['the release train', 'the books deploy'],
    );
  });

  test(
    'a queued deploy keeps a bay, and one held for another session none',
    () {
      final held = job(
        'books',
        hold: const AgentWait(projectName: null, blockers: []),
      );
      expect(heldFor(DeployQueue(waiting: [held])), isEmpty);
      expect(heldFor(DeployQueue(waiting: [held, job('health')])), [
        'the health deploy',
      ]);
    },
  );
}
