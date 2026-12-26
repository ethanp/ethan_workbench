import 'package:path/path.dart' as path;

import '../deploy/deploy_platform.dart';
import 'workbench_project.dart';

/// One item of the project list: a project with a repo of its own, or a
/// repo group of every project that shares one git repo (a monorepo's apps).
sealed class const ProjectListEntry() {
  /// The name the list shows for this entry, and orders it by.
  String get title;

  /// Only the projects that install on one of [platforms], for a list of
  /// targets; an entry with none of them left is dropped.
  static List<ProjectListEntry> installableOn(
    List<ProjectListEntry> entries,
    List<DeployPlatform> platforms,
  ) => [
    for (final ProjectListEntry entry in entries)
      ...switch (entry) {
        SingleProjectEntry(:final project) => [
          if (platforms.any(project.supports)) entry,
        ],
        RepoGroupEntry(:final gitRoot, :final projects) => [
          if (projects.any((project) => platforms.any(project.supports)))
            RepoGroupEntry(
              gitRoot: gitRoot,
              projects: projects
                  .where((project) => platforms.any(project.supports))
                  .toList(),
            ),
        ],
      },
  ];

  /// Entries in alphabetical order of [title], ignoring case, whatever order
  /// [projects] come in. Projects sharing a git root collapse into one
  /// [RepoGroupEntry], itself alphabetical; a project alone in its repo, or
  /// with no repo ([gitRootOf] returns null), stays a [SingleProjectEntry].
  static List<ProjectListEntry> alphabetical(
    List<WorkbenchProject> projects, {
    required String? Function(String projectPath) gitRootOf,
  }) {
    final projectsByGitRoot = <String, List<WorkbenchProject>>{};
    final gitRootByProjectId = <String, String>{};
    final List<WorkbenchProject> projectsByName = [...projects]
      ..sort(
        (left, right) =>
            left.name.toLowerCase().compareTo(right.name.toLowerCase()),
      );
    for (final project in projectsByName) {
      final String? gitRoot = gitRootOf(project.path);
      if (gitRoot == null) continue;
      final String normalizedRoot = path.normalize(gitRoot);
      gitRootByProjectId[project.projectId] = normalizedRoot;
      projectsByGitRoot.putIfAbsent(normalizedRoot, () => []).add(project);
    }

    final entries = <ProjectListEntry>[];
    final placedGitRoots = <String>{};
    for (final project in projectsByName) {
      final String? gitRoot = gitRootByProjectId[project.projectId];
      final List<WorkbenchProject>? repoProjects = gitRoot == null
          ? null
          : projectsByGitRoot[gitRoot];
      if (gitRoot == null || repoProjects == null || repoProjects.length < 2) {
        entries.add(SingleProjectEntry(project));
        continue;
      }
      if (!placedGitRoots.add(gitRoot)) continue;
      entries.add(RepoGroupEntry(gitRoot: gitRoot, projects: repoProjects));
    }
    return entries..sort(
      (left, right) =>
          left.title.toLowerCase().compareTo(right.title.toLowerCase()),
    );
  }
}

class const SingleProjectEntry(final WorkbenchProject project)
    extends ProjectListEntry {
  @override
  String get title => project.name;
}

class const RepoGroupEntry({
  required final String gitRoot,

  /// In alphabetical order: two or more, unless narrowed by
  /// [ProjectListEntry.installableOn].
  required final List<WorkbenchProject> projects,
}) extends ProjectListEntry {
  String get repoName => path.basename(gitRoot);

  @override
  String get title => repoName;
}
