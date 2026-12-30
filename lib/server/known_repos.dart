import 'package:path/path.dart' as path;

import '../projects/checkout_source_repos.dart';
import '../projects/source_repos_snapshot.dart';
import '../projects/workbench_project.dart';

/// The git repos of the listed projects, by the ids the phone uses. An id is
/// only looked up here, never made into a path, so a request cannot reach a
/// folder the project list does not show.
class KnownRepos({
  required final CheckoutSourceRepos sourceRepos,
  required final Future<List<WorkbenchProject>> Function() listProjects,

  /// Repo ids are git roots relative to this folder.
  required final String workspaceFolder,
}) {
  Map<String, List<WorkbenchProject>> _projectsByGitRoot = const {};

  Iterable<WorkbenchProject> get projects =>
      _projectsByGitRoot.values.expand((repoProjects) => repoProjects);

  Iterable<String> get gitRoots => _projectsByGitRoot.keys;

  Future<void> refresh() async {
    final projectsByGitRoot = <String, List<WorkbenchProject>>{};
    for (final project in await listProjects()) {
      final String? gitRoot = sourceRepos.gitRootOf(project.path);
      if (gitRoot == null) continue;
      projectsByGitRoot.putIfAbsent(gitRoot, () => []).add(project);
    }
    _projectsByGitRoot = projectsByGitRoot;
  }

  /// Null when no listed project is in a repo by that id.
  Future<String?> gitRootOf(String repoId) async {
    if (_gitRootKnownAs(repoId) case final gitRoot?) return gitRoot;
    // It may have been added since the projects were last listed.
    await refresh();
    return _gitRootKnownAs(repoId);
  }

  /// Null when it is not listed, or is in no repo.
  Future<WorkbenchProject?> projectOf(String projectId) async {
    if (_projectKnownAs(projectId) case final project?) return project;
    await refresh();
    return _projectKnownAs(projectId);
  }

  String? _gitRootKnownAs(String repoId) => _projectsByGitRoot.keys
      .where((gitRoot) => _repoId(gitRoot) == repoId)
      .firstOrNull;

  WorkbenchProject? _projectKnownAs(String projectId) =>
      projects.where((project) => project.projectId == projectId).firstOrNull;

  String _repoId(String gitRoot) =>
      path.relative(gitRoot, from: workspaceFolder);

  SourceReposSnapshot get snapshot => SourceReposSnapshot(
    repos: [
      for (final MapEntry(key: gitRoot, value: repoProjects)
          in _projectsByGitRoot.entries)
        SourceRepoSnapshot(
          repoId: _repoId(gitRoot),
          gitRoot: gitRoot,
          counts: sourceRepos.repoCounts(gitRoot),
          lineAgeSubtitle: sourceRepos.lineAgeSubtitle(gitRoot),
          projects: [
            for (final project in repoProjects)
              SourceProjectSnapshot(
                projectId: project.projectId,
                path: project.path,
                counts: sourceRepos.folderCounts(project),
              ),
          ],
        ),
    ],
    fleetLineAgeSubtitle: sourceRepos.fleetLineAgeSubtitle,
    agents: sourceRepos.agents,
  );
}
