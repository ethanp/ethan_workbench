import 'package:flutter_test/flutter_test.dart';

import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/run/local_run_key.dart';
import 'package:workbench/run/local_run_state.dart';

void main() {
  test('DeployJob queue chrome ignores log growth', () {
    final running = DeployJob(
      jobId: 'job-1',
      projectId: 'books',
      projectName: 'books',
      platform: DeployPlatform.ios,
      force: false,
      status: DeployJobStatus.running,
      log: 'a',
      createdAt: DateTime(2026, 1, 1),
    );
    expect(running.sameQueueChromeAs(running.copyWith(log: 'ab')), isTrue);
    expect(
      running.sameQueueChromeAs(
        running.copyWith(status: DeployJobStatus.succeeded),
      ),
      isFalse,
    );
  });

  test('LocalRunState row chrome ignores log growth', () {
    const running = LocalRunState(
      status: LocalRunStatus.running,
      log: 'a',
      readyForKeyCommands: true,
      projectId: 'books',
      deviceKey: 'meSim',
    );
    expect(running.sameRowChromeAs(running.copyWith(log: 'ab')), isTrue);
    expect(
      running.sameRowChromeAs(running.copyWith(readyForKeyCommands: false)),
      isFalse,
    );
    expect(running.runKey, LocalRunKey(projectId: 'books', deviceKey: 'meSim'));
  });
}
