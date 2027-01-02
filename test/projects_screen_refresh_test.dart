import 'package:workbench/agents/agent_work.dart';
import 'package:workbench/backups/backup_report.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy.dart';
import 'package:workbench/deploy/deploy_queue.dart';
import 'package:workbench/deploy/deploy_run_record.dart';
import 'package:workbench/deploy/deploy_trigger.dart';
import 'package:workbench/projects/checkout_source_repos.dart';
import 'package:workbench/projects/projects_screen.dart';
import 'package:workbench/projects/source_changes_progress.dart';
import 'package:workbench/projects/workbench_project.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('automatically rechecks source changes every 30 seconds', (
    tester,
  ) async {
    var sourceChangeEvaluations = 0;
    const project = WorkbenchProject(
      projectId: 'books',
      name: 'books',
      path: '/tmp/books',
      platforms: {DeployPlatform.ios},
    );
    final trigger = DeployTrigger(
      sourceRepos: CheckoutSourceRepos(
        flutterRoots: const [],
        agentsAtWork: null,
      ),
      listProjects: () async => const [project],
      evaluateSourceChanges:
          ({void Function(SourceChangesProgress progress)? onProgress}) async {
            sourceChangeEvaluations++;
            return const [project];
          },
      startDeploy: ({
        required String projectId,
        required Deploy deploy,
      }) async => throw UnimplementedError(),
      fetchJob: (jobId) async => throw UnimplementedError(),
      fetchActiveJob: () async => null,
      listDeployHistory: ({startedBefore}) async => const <DeployRunRecord>[],
      fetchBackupReport: () async => const BackupReport(apps: []),
      fetchFactoryReport: () => throw UnimplementedError(),
      fetchFactoryVitals: () => throw UnimplementedError(),
      fetchReleaseTrain: () => throw UnimplementedError(),
      fetchTestRuns: () => throw UnimplementedError(),
      fetchFactoryTimeline: ({required since}) => throw UnimplementedError(),
      pauseFactory: () async {},
      resumeFactory: () async {},
      stopFactory: ({ownerId}) async {},
      fetchOpenAgents: () async => const OpenAgents(agents: []),
      fetchSlowChecks: () => throw UnimplementedError(),
      fetchDeployQueue: () async => const DeployQueue(),
      cancelQueuedDeploy: (jobId) async {},
      cancelOngoingDeploy: () async {},
      reorderQueuedDeploy: ({required jobId, required toIndex}) async {},
      startHeldDeploy: (_) async {},
    );

    await tester.pumpWidget(
      MaterialApp(home: ProjectsScreen(trigger: trigger)),
    );
    await tester.pump();
    expect(sourceChangeEvaluations, 1);

    await tester.pump(const Duration(seconds: 30));
    await tester.pump();
    expect(sourceChangeEvaluations, 2);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
