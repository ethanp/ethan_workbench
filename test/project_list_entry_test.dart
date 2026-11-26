import 'package:ethan_workbench/deploy/deploy_platform.dart';
import 'package:ethan_workbench/projects/project_list_entry.dart';
import 'package:ethan_workbench/projects/workbench_project.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  WorkbenchProject project(String projectId, String projectPath) =>
      WorkbenchProject(
        projectId: projectId,
        name: projectId,
        path: projectPath,
        platforms: const {DeployPlatform.ios},
      );

  final gitRootByPath = {
    '/code/monorepo/apps/ios_app': '/code/monorepo',
    '/code/monorepo/apps/macos_app': '/code/monorepo',
    '/code/workouts': '/code/workouts',
  };

  test('apps sharing a repo join one group where the first of them was', () {
    final List<ProjectListEntry> entries = ProjectListEntry.groupedByRepo([
      project('monorepo/apps/ios_app', '/code/monorepo/apps/ios_app'),
      project('workouts', '/code/workouts'),
      project('monorepo/apps/macos_app', '/code/monorepo/apps/macos_app'),
      project('remote_only', '/elsewhere/remote_only'),
    ], gitRootOf: (projectPath) => gitRootByPath[projectPath]);

    expect(entries, hasLength(3));
    final repoGroup = entries[0] as RepoGroupEntry;
    expect(repoGroup.repoName, 'monorepo');
    expect(repoGroup.projects.map((project) => project.projectId), [
      'monorepo/apps/ios_app',
      'monorepo/apps/macos_app',
    ]);
    expect((entries[1] as SingleProjectEntry).project.projectId, 'workouts');
    expect((entries[2] as SingleProjectEntry).project.projectId, 'remote_only');
  });
}
