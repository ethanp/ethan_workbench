import 'package:path/path.dart' as path;

import 'workbench_project.dart';

/// One item of the project list: a project with a repo of its own, or a
/// repo group of every project that shares one git repo (a monorepo's apps).
sealed class const ProjectListEntry() {
  /// Projects in catalog order. Projects sharing a git root collapse into
  /// one [RepoGroupEntry] where the first of them was; a project alone in
  /// its repo, or with no repo ([gitRootOf] returns null), stays a
  /// [SingleProjectEntry].
  static List<ProjectListEntry> groupedByRepo(
    List<WorkbenchProject> projects, {
    required String? Function(String projectPath) gitRootOf,
  }) {
    final projectsByGitRoot = <String, List<WorkbenchProject>>{};
    final gitRootByProjectId = <String, String>{};
    for (final project in projects) {
      final String? gitRoot = gitRootOf(project.path);
      if (gitRoot == null) continue;
      final String normalizedRoot = path.normalize(gitRoot);
      gitRootByProjectId[project.projectId] = normalizedRoot;
      projectsByGitRoot.putIfAbsent(normalizedRoot, () => []).add(project);
    }

    final entries = <ProjectListEntry>[];
    final placedGitRoots = <String>{};
    for (final project in projects) {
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
    return entries;
  }
}

class const SingleProjectEntry(final WorkbenchProject project)
    extends ProjectListEntry;

class const RepoGroupEntry({
  required final String gitRoot,

  /// Two or more, in catalog order.
  required final List<WorkbenchProject> projects,
}) extends ProjectListEntry {
  String get repoName => path.basename(gitRoot);
}
