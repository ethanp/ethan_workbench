import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:flutter_test/flutter_test.dart';

DeployJob _job({DateTime? startedAt}) => DeployJob(
  jobId: 'job',
  projectId: 'books',
  projectName: 'books',
  platform: DeployPlatform.ios,
  force: false,
  status: DeployJobStatus.running,
  log: '',
  createdAt: DateTime(2026, 1, 1, 10),
  startedAt: startedAt,
);

void main() {
  test('run time is measured from when the job began running', () {
    final DateTime enqueuedAt = DateTime(2026, 1, 1, 10);
    final DateTime beganRunningAt = DateTime(2026, 1, 1, 10, 5);

    expect(_job().runStartedAt, enqueuedAt);
    expect(_job(startedAt: beganRunningAt).runStartedAt, beganRunningAt);
  });

  test('start time survives a JSON round trip', () {
    final DateTime beganRunningAt = DateTime(2026, 1, 1, 10, 5);

    final DeployJob restored = DeployJob.fromJson(
      _job(startedAt: beganRunningAt).toJson(),
    );

    expect(restored.startedAt, beganRunningAt);
    expect(restored.createdAt, DateTime(2026, 1, 1, 10));
  });
}
