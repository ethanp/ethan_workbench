import 'dart:io';

import 'package:ethan_utils/ethan_utils.dart';

import 'package:workbench/backups/mac_backups_folder.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/projects/project_scanner.dart';
import 'package:workbench/projects/workbench_project.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

class _PubspecProjectTree(final Directory root) {
  Future<void> addProject(
    String relativePath, {
    Set<DeployPlatform> platforms = const {},
  }) async {
    final projectDirectory = Directory(path.join(root.path, relativePath));
    await projectDirectory.create(recursive: true);
    await File(path.join(projectDirectory.path, 'pubspec.yaml'))
        .writeAsString('name: ${path.basename(relativePath)}\n');
    for (final platform in platforms) {
      await Directory(path.join(projectDirectory.path, platform.name)).create();
    }
  }
}

void main() {
  late Directory workspace;
  late Directory flutterRoot;
  late _PubspecProjectTree projectTree;

  setUp(() async {
    workspace = await Directory.systemTemp.createTemp(
      'workbench_project_scanner_',
    );
    flutterRoot = await Directory(path.join(workspace.path, 'Flutter'))
        .create();
    projectTree = _PubspecProjectTree(flutterRoot);
  });

  tearDown(() async {
    await workspace.delete(recursive: true);
  });

  test('git repos beside the Flutter root are source-only projects', () async {
    await projectTree.addProject(
      'health',
      platforms: const {DeployPlatform.ios},
    );
    for (final repoName in ['infra', 'agent-rules', '.hidden_repo']) {
      await Directory(path.join(workspace.path, repoName, '.git'))
          .create(recursive: true);
    }
    final repoWithPubspec = Directory(path.join(workspace.path, 'tools'));
    await Directory(path.join(repoWithPubspec.path, 'ios'))
        .create(recursive: true);
    await File(path.join(repoWithPubspec.path, 'pubspec.yaml'))
        .writeAsString('name: tools\n');
    await File(path.join(repoWithPubspec.path, '.git'))
        .writeAsString('gitdir: elsewhere\n');
    await Directory(path.join(workspace.path, 'plans')).create();

    final projects = await ProjectCatalog(
      flutterRoots: [flutterRoot.path],
      macBackupsFolder: MacBackupsFolder(
        path.join(workspace.path, 'no_backups'),
      ),
    ).listProjects();

    expect(projects.map((project) => project.projectId), [
      'agent-rules',
      'health',
      'infra',
      'tools',
    ]);
    final List<WorkbenchProject> workspaceRepos = projects.whereL(
      (project) => project.projectId != 'health',
    );
    expect(
      workspaceRepos.every(
        (project) =>
            !project.isDeployable &&
            path.equals(path.dirname(project.path), workspace.path),
      ),
      isTrue,
    );
  });

  test('discovers libraries and deployable apps', () async {
    await projectTree.addProject('ethan_ui');
    await projectTree.addProject('ethan_sync');
    await projectTree.addProject('ethan_utils');
    await projectTree.addProject('viant_core');
    await projectTree.addProject(
      'health',
      platforms: const {DeployPlatform.ios, DeployPlatform.macos},
    );

    final projects = await ProjectCatalog(
      flutterRoots: [flutterRoot.path],
      macBackupsFolder: MacBackupsFolder(
        path.join(flutterRoot.path, 'no_backups'),
      ),
    ).listProjects();

    expect(projects.map((project) => project.projectId), [
      'ethan_sync',
      'ethan_ui',
      'ethan_utils',
      'health',
      'viant_core',
    ]);
    expect(
      projects
          .singleWhere((project) => project.projectId == 'health')
          .platforms,
      const {DeployPlatform.ios, DeployPlatform.macos},
    );
    expect(
      projects
          .where((project) => project.projectId != 'health')
          .every((project) => !project.isDeployable),
      isTrue,
    );
  });

  test('pubspec project is a boundary for nested examples', () async {
    await projectTree.addProject('ethan_ui');
    await projectTree.addProject(
      path.join('ethan_ui', 'example'),
      platforms: const {DeployPlatform.ios},
    );

    final projects = await ProjectCatalog(
      flutterRoots: [flutterRoot.path],
      macBackupsFolder: MacBackupsFolder(
        path.join(flutterRoot.path, 'no_backups'),
      ),
    ).listProjects();

    expect(projects.map((project) => project.projectId), ['ethan_ui']);
  });

  test('sync app projects carry the newest backup on this Mac', () async {
    await projectTree.addProject('ethan_ui');
    await projectTree.addProject(
      'viant/apps/viant_ios',
      platforms: const {DeployPlatform.ios},
    );
    await projectTree.addProject(
      'workouts',
      platforms: const {DeployPlatform.ios},
    );
    for (final syncApp in ['viant', 'workouts']) {
      await File(path.join(flutterRoot.path, syncApp, 'db', 'powersync.yaml'))
          .create(recursive: true);
    }
    final macBackupsRoot = path.join(flutterRoot.path, 'backups');
    final olderDump = File(
      path.join(macBackupsRoot, 'viant', 'viant_2026-11-14.dump'),
    );
    final newerDump = File(
      path.join(macBackupsRoot, 'viant', 'viant_2026-11-15.dump'),
    );
    final partialDump = File(
      path.join(macBackupsRoot, 'viant', 'viant_2026-11-16.dump.partial'),
    );
    for (final dump in [olderDump, newerDump, partialDump]) {
      await dump.create(recursive: true);
    }
    await olderDump.setLastModified(DateTime(2026, 11, 14, 3));
    await newerDump.setLastModified(DateTime(2026, 11, 15, 3));
    await partialDump.setLastModified(DateTime(2026, 11, 16, 3));

    await File(path.join(macBackupsRoot, 'last_dump_status.json'))
        .writeAsString(
          '{"ok": false, "dumps": [], "warnings": ['
          '"viant: dump failed", "workouts_extra: dump failed"]}',
        );
    await File(
      path.join(macBackupsRoot, 'last_restore_check.json'),
    ).writeAsString(
      '{"finishedAt": "2026-11-15T11:00:00+00:00", "ok": false, "results": ['
      '{"database": "workouts", "dump": "", "outcome": "ok"},'
      '{"database": "viant", "dump": "x", "outcome": "restore failed"}]}',
    );

    final projects = await ProjectCatalog(
      flutterRoots: [flutterRoot.path],
      macBackupsFolder: MacBackupsFolder(macBackupsRoot),
    ).listProjects();
    WorkbenchProject projectWithId(String projectId) =>
        projects.singleWhere((project) => project.projectId == projectId);

    expect(projectWithId('ethan_ui').syncDatabaseBackup, isNull);
    expect(
      projectWithId('viant/apps/viant_ios').syncDatabaseBackup?.databaseName,
      'viant',
    );
    expect(
      projectWithId('viant/apps/viant_ios').syncDatabaseBackup?.lastBackupAt,
      DateTime(2026, 11, 15, 3),
    );
    expect(projectWithId('workouts').syncDatabaseBackup?.lastBackupAt, isNull);
    expect(projectWithId('workouts').syncDatabaseBackup?.isOverdue, isTrue);
    final viantBackup = projectWithId('viant/apps/viant_ios')
        .syncDatabaseBackup!;
    expect(viantBackup.dumpRunProblems, ['viant: dump failed']);
    expect(viantBackup.restoreCheck?.outcome, 'restore failed');
    expect(
      projectWithId('workouts').syncDatabaseBackup?.dumpRunProblems,
      isEmpty,
    );
    expect(
      projectWithId('workouts').syncDatabaseBackup?.restoreCheck?.passed,
      isTrue,
    );

    final viantFromJson = WorkbenchProject.fromJson(
      projectWithId('viant/apps/viant_ios').toJson(),
    );
    expect(
      viantFromJson.syncDatabaseBackup?.lastBackupAt?.toLocal(),
      DateTime(2026, 11, 15, 3),
    );
    expect(viantFromJson.syncDatabaseBackup?.dumpRunProblems, [
      'viant: dump failed',
    ]);
    expect(
      viantFromJson.syncDatabaseBackup?.restoreCheck?.outcome,
      'restore failed',
    );
  });
}
