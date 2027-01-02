import 'package:workbench/agents/agent_work.dart';
import 'package:workbench/backups/backup_report.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy.dart';
import 'package:workbench/deploy/deploy_queue.dart';
import 'package:workbench/deploy/deploy_run_record.dart';
import 'package:workbench/deploy/deploy_trigger.dart';
import 'package:workbench/projects/checkout_source_repos.dart';
import 'package:workbench/projects/projects_catalog.dart';
import 'package:workbench/projects/source_changes_progress.dart';
import 'package:workbench/projects/workbench_project.dart';
import 'package:flutter_test/flutter_test.dart';

class _CatalogTestScenario(final List<WorkbenchProject> suppliedProjects) {
  DeployTrigger get trigger {
    return DeployTrigger(
      sourceRepos: CheckoutSourceRepos(
        flutterRoots: const [],
        agentsAtWork: null,
      ),
      listProjects: () async => suppliedProjects,
      evaluateSourceChanges: ({
        void Function(SourceChangesProgress progress)? onProgress,
      }) async => suppliedProjects,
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
  }
}

void main() {
  test('empty platforms survive JSON roundtrip', () {
    const library = WorkbenchProject(
      projectId: 'ethan_utils',
      name: 'ethan_utils',
      path: '/tmp/ethan_utils',
      platforms: {},
    );

    final restored = WorkbenchProject.fromJson(library.toJson());

    expect(restored.platforms, isEmpty);
    expect(restored.isDeployable, isFalse);
  });

  test('missing legacy platforms field defaults to iOS', () {
    final restored = WorkbenchProject.fromJson({
      'projectId': 'legacy_app',
      'name': 'legacy_app',
      'path': '/tmp/legacy_app',
    });

    expect(restored.platforms, {DeployPlatform.ios});
    expect(restored.isDeployable, isTrue);
  });

  test('successful deploy updates the selected platform', () {
    final justFinished = DateTime(2026, 8, 29, 13, 20);
    final updated =
        WorkbenchProject(
          projectId: 'health',
          name: 'health',
          path: '/tmp/health',
          platforms: const {DeployPlatform.ios, DeployPlatform.macos},
          sourceStatus: const {
            DeployPlatform.ios: DeploySourceStatus.changed,
            DeployPlatform.macos: DeploySourceStatus.unchanged,
          },
          lastDeployedAt: {DeployPlatform.ios: DateTime(2026, 8, 24)},
        ).withSuccessfulDeploy(
          platform: DeployPlatform.ios,
          deployedAt: justFinished,
        );

    expect(
      updated.sourceStatusFor(DeployPlatform.ios),
      DeploySourceStatus.unchanged,
    );
    expect(updated.lastDeployedAtFor(DeployPlatform.ios), justFinished);
    expect(
      updated.sourceStatusFor(DeployPlatform.macos),
      DeploySourceStatus.unchanged,
    );
  });

  test(
    'desktop catalog includes libraries and gives them no platforms',
    () async {
      const library = WorkbenchProject(
        projectId: 'ethan_utils',
        name: 'ethan_utils',
        path: '/tmp/ethan_utils',
        platforms: {},
      );
      final catalog = ProjectsCatalog(
        trigger: _CatalogTestScenario(const [library]).trigger,
      );

      await catalog.load(evaluateChanges: false);

      expect(catalog.projects, const [library]);
      catalog.dispose();
    },
  );

  test('libraries are listed too, since they are committed', () async {
    const library = WorkbenchProject(
      projectId: 'ethan_utils',
      name: 'ethan_utils',
      path: '/tmp/ethan_utils',
      platforms: {},
    );
    const app = WorkbenchProject(
      projectId: 'health',
      name: 'health',
      path: '/tmp/health',
      platforms: {DeployPlatform.ios},
    );
    final catalog = ProjectsCatalog(
      trigger: _CatalogTestScenario(const [library, app]).trigger,
    );

    await catalog.load(evaluateChanges: false);

    expect(catalog.projects, const [library, app]);
    catalog.dispose();
  });
}
