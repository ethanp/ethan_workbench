import 'dart:async';

import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;

import '../agents/agent_work.dart';
import '../commit/file_diff.dart';
import '../commit/landed_repo.dart';
import '../commit/repo_working_tree.dart';
import '../commit/uncommitted_change_counts.dart';
import '../line_age/line_age_analysis.dart';
import '../projects/source_repos.dart';
import '../projects/source_repos_snapshot.dart';
import '../projects/workbench_project.dart';
import 'deploy_http_client.dart';
import 'remote_line_age.dart';
import 'remote_working_tree.dart';

const _log = ELogger('RemoteSourceRepos');

/// The Mac's repos, as they were last described. Knows none until then, and
/// keeps the last description while the Mac cannot be reached.
class RemoteSourceRepos({
  required final DeployServerClient server,

  /// Describes the repos as last counted.
  required final Future<SourceReposSnapshot> Function() _readRepos,

  /// Describes them once the Mac has counted again. The phone's reads what is
  /// synced instead, as its open screen already has the Mac count.
  required final Future<SourceReposSnapshot> Function() _recountRepos,
}) extends ChangeNotifier implements SourceRepos {
  Map<String, SourceRepoSnapshot> _reposByGitRoot = const {};
  Map<String, SourceRepoSnapshot> _reposByProjectPath = const {};
  Map<String, SourceProjectSnapshot> _projectsById = const {};
  String _fleetLineAgeSubtitle = '…';
  List<AgentWork> _agents = const [];

  /// Where the Mac keeps each repo asked about by [landedRepo], which the
  /// project list may not show.
  final Map<String, String> _landedRepoPathsByGitRoot = {};

  @override
  String? gitRootOf(String projectPath) =>
      _reposByProjectPath[projectPath]?.gitRoot;

  @override
  UncommittedChangeCounts? repoCounts(String gitRoot) =>
      _reposByGitRoot[gitRoot]?.counts;

  @override
  UncommittedChangeCounts? folderCounts(WorkbenchProject project) =>
      _projectsById[project.projectId]?.counts;

  @override
  List<String> changedReposAmong(Iterable<WorkbenchProject> projects) {
    final Set<String> gitRoots = projects
        .map((project) => gitRootOf(project.path))
        .nonNulls
        .toSet();
    return gitRoots.whereL((gitRoot) => !(repoCounts(gitRoot)?.isClean ?? true))
      ..sort(
        (left, right) => path
            .basename(left)
            .toLowerCase()
            .compareTo(path.basename(right).toLowerCase()),
      );
  }

  @override
  String lineAgeSubtitle(String gitRoot) =>
      _reposByGitRoot[gitRoot]?.lineAgeSubtitle ?? '…';

  @override
  List<AgentWork> get agents => _agents;

  @override
  String get fleetLineAgeSubtitle => _fleetLineAgeSubtitle;

  @override
  Future<void> loadBeforeProjects() => _describeFrom(_readRepos);

  @override
  Future<void> refreshCounts(Iterable<WorkbenchProject> projects) =>
      _describeFrom(_recountRepos);

  Future<void> _describeFrom(
    Future<SourceReposSnapshot> Function() describeRepos,
  ) async {
    final SourceReposSnapshot snapshot;
    try {
      snapshot = await describeRepos();
    } catch (error, stackTrace) {
      // The project list explains an unreachable Mac; this only fills it in.
      _log.warn('Could not read the repos', error, stackTrace);
      return;
    }
    _reposByGitRoot = {for (final repo in snapshot.repos) repo.gitRoot: repo};
    _reposByProjectPath = {
      for (final repo in snapshot.repos)
        for (final project in repo.projects) project.path: repo,
    };
    _projectsById = {
      for (final repo in snapshot.repos)
        for (final project in repo.projects) project.projectId: project,
    };
    _fleetLineAgeSubtitle = snapshot.fleetLineAgeSubtitle;
    _agents = snapshot.agents;
    notifyListeners();
  }

  @override
  Future<void> measureLineAge(Iterable<WorkbenchProject> projects) async {
    try {
      await server.postJson('/repos/line-age/measure', const {}, (_) {});
    } catch (error, stackTrace) {
      _log.warn('Could not start measuring Line age', error, stackTrace);
    }
  }

  @override
  RepoWorkingTree workingTreeOf(String gitRoot) => RemoteWorkingTree(
    server: server,
    repoId: _reposByGitRoot[gitRoot]!.repoId,
    name: path.basename(gitRoot),
    unfinishedAgents: agents.unfinishedIn(gitRoot),
  );

  @override
  UncommittedDiff folderDiffOf(WorkbenchProject project) => RemoteDiff(
    server: server,
    query: {'projectId': project.projectId},
    name: project.name,
  );

  @override
  UncommittedDiff sessionDiffOf(AgentWork agent, SessionRepoDiff repoDiff) =>
      RemoteDiff(
        server: server,
        query: {'sessionId': agent.sessionId, 'gitRoot': repoDiff.gitRoot},
        name: repoDiff.repoName,
      );

  @override
  Future<LandedRepo> landedRepo(String repoPath, List<CommitRun> runs) async {
    final LandedRepo repo = await server.postJson('/repos/landed', {
      'repo': repoPath,
      'runs': [for (final run in runs) run.toJson()],
    }, LandedRepo.fromJson);
    _landedRepoPathsByGitRoot[repo.gitRoot] = repoPath;
    return repo;
  }

  @override
  Future<DiffImagePreview> landedImage(String repoPath, DiffBlobs blobs) =>
      server.postJson('/repos/landed/image', {
        'repo': repoPath,
        'before': blobs.before,
        'after': blobs.after,
      }, DiffImagePreview.fromJson);

  @override
  LineAgeAnalysis lineAgeOf(String gitRoot) => RemoteLineAge(
    server: server,
    query: switch (_reposByGitRoot[gitRoot]) {
      final SourceRepoSnapshot listed => {'repoId': listed.repoId},
      null => {'checkout': _landedRepoPathsByGitRoot[gitRoot]!},
    },
    title: path.basename(gitRoot),
    comparesRepos: false,
  );

  @override
  LineAgeAnalysis fleetLineAge() => RemoteLineAge.fleet(server: server);
}
