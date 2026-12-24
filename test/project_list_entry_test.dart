import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/projects/project_list_entry.dart';
import 'package:workbench/projects/workbench_project.dart';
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

  test('apps sharing a repo join one group, placed by the repo name', () {
    final List<ProjectListEntry> entries = ProjectListEntry.alphabetical([
      project('workouts', '/code/workouts'),
      project('monorepo/apps/macos_app', '/code/monorepo/apps/macos_app'),
      project('remote_only', '/elsewhere/remote_only'),
      project('monorepo/apps/ios_app', '/code/monorepo/apps/ios_app'),
    ], gitRootOf: (projectPath) => gitRootByPath[projectPath]);

    expect(entries, hasLength(3));
    final repoGroup = entries[0] as RepoGroupEntry;
    expect(repoGroup.repoName, 'monorepo');
    expect(repoGroup.projects.map((project) => project.projectId), [
      'monorepo/apps/ios_app',
      'monorepo/apps/macos_app',
    ]);
    expect((entries[1] as SingleProjectEntry).project.projectId, 'remote_only');
    expect((entries[2] as SingleProjectEntry).project.projectId, 'workouts');
  });

  test('a repo group sorts by its repo name, not by its apps', () {
    final List<ProjectListEntry> entries = ProjectListEntry.alphabetical(
      [
        project('app_a', '/code/zeta/app_a'),
        project('app_b', '/code/zeta/app_b'),
        project('health', '/code/health'),
      ],
      gitRootOf: (projectPath) =>
          projectPath.startsWith('/code/zeta/') ? '/code/zeta' : null,
    );

    expect(entries.map((entry) => entry.title), ['health', 'zeta']);
  });

  test('changed projects stay in alphabetical order, ignoring case', () {
    final List<ProjectListEntry> entries = ProjectListEntry.alphabetical([
      project('workouts', '/code/workouts').copyWith(
        sourceStatus: const {DeployPlatform.ios: DeploySourceStatus.changed},
      ),
      project('Health', '/code/health'),
      project('books', '/code/books'),
    ], gitRootOf: (_) => null);

    expect(entries.map((entry) => entry.title), [
      'books',
      'Health',
      'workouts',
    ]);
  });
}
