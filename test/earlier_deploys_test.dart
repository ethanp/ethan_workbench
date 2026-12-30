import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy_run_record.dart';
import 'package:workbench/deploy/earlier_deploys.dart';

void main() {
  DeployRunRecord run(
    int hour,
    DeployJobStatus status, {
    List<String> stages = const ['checking', 'building', 'installing'],
  }) => DeployRunRecord(
    runId: '$hour',
    projectId: 'books',
    projectName: 'books',
    platform: DeployPlatform.ios,
    force: false,
    status: status,
    startedAt: DateTime(2026, 1, 1, hour),
    stageDurations: {for (final stage in stages) stage: Duration.zero},
  );

  int? installedHour(List<DeployRunRecord> runs) =>
      EarlierDeploys(runs: runs).installedSourceReadAt?.hour;

  test('failed, cancelled and uninstalled deploys left the old version', () {
    expect(
      installedHour([
        run(9, DeployJobStatus.failed),
        run(8, DeployJobStatus.notOnPhone),
        run(7, DeployJobStatus.cancelled),
        run(6, DeployJobStatus.succeeded),
        run(5, DeployJobStatus.succeeded),
      ]),
      6,
    );
  });

  test('Install again put in what the failed deploy had built', () {
    expect(
      installedHour([
        run(9, DeployJobStatus.succeeded, stages: ['installing']),
        run(8, DeployJobStatus.failed, stages: ['checking', 'building']),
        run(6, DeployJobStatus.succeeded),
      ]),
      8,
    );
  });

  test('a deploy that found nothing changed shows the source is installed', () {
    expect(
      installedHour([
        run(9, DeployJobStatus.succeeded, stages: ['checking']),
        run(6, DeployJobStatus.succeeded),
      ]),
      9,
    );
  });

  test('a run from before stage times were kept counts as a whole deploy', () {
    expect(installedHour([run(6, DeployJobStatus.succeeded, stages: [])]), 6);
    expect(installedHour([]), isNull);
  });
}
