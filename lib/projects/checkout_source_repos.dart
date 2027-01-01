import 'package:ethan_sync/headless.dart' show LlmProxy;
import 'package:ethan_utils/headless.dart';
import 'package:path/path.dart' as path;

import '../agents/agent_work.dart';
import '../agents/agents_at_work.dart';
import '../app_identity.dart';
import '../commit/checkout_working_tree.dart';
import '../commit/commit_message_writer.dart';
import '../commit/file_diff.dart';
import '../commit/git_working_tree.dart';
import '../commit/landed_repo.dart';
import '../commit/repo_working_tree.dart';
import '../commit/uncommitted_change_counts.dart';
import '../commit/uncommitted_changes_cache.dart';
import '../line_age/flutter_git_repos.dart';
import '../line_age/flutter_line_age.dart';
import '../line_age/line_age_analysis.dart';
import '../line_age/line_age_analysis_cancelled.dart';
import '../line_age/line_age_analyzer.dart';
import '../line_age/line_age_cache.dart';
import 'source_repos.dart';
import 'workbench_project.dart';

const _log = ELogger('CheckoutSourceRepos');

/// The git checkouts on this Mac.
class CheckoutSourceRepos({
  /// Where Line age finds the fleet's repos.
  required final List<String> flutterRoots,

  /// Defaults to one that asks the home server's LLM.
  final CommitMessageWriter? _messageWriter,

  /// Null leaves [agents] empty.
  required final AgentsAtWork? agentsAtWork,
}) implements SourceRepos {
  late final CommitMessageWriter _writer =
      _messageWriter ??
      CommitMessageWriter(
        llmProxy: LlmProxy.fromEnv(appName: AppIdentity.syncAppName),
      );
  List<AgentWork> _agents = const [];
  final ChangeListeners _agentListeners = ChangeListeners();

  /// A recount of one repo must not forget who is changing the others.
  final Set<String> _gitRootsSeen = {};

  @override
  void addListener(void Function() listener) {
    _agentListeners.addListener(listener);
    UncommittedChangesCache.instance.addListener(listener);
    LineAgeCache.instance.addListener(listener);
  }

  @override
  void removeListener(void Function() listener) {
    _agentListeners.removeListener(listener);
    UncommittedChangesCache.instance.removeListener(listener);
    LineAgeCache.instance.removeListener(listener);
  }

  @override
  String? gitRootOf(String projectPath) {
    final String? gitRoot = LineAgeAnalyzer.findGitRoot(projectPath);
    return gitRoot == null ? null : path.normalize(gitRoot);
  }

  @override
  UncommittedChangeCounts? repoCounts(String gitRoot) =>
      UncommittedChangesCache.instance.countsForRepoOf(gitRoot);

  @override
  UncommittedChangeCounts? folderCounts(WorkbenchProject project) =>
      UncommittedChangesCache.instance.countsForFolder(project.path);

  @override
  List<String> changedReposAmong(Iterable<WorkbenchProject> projects) =>
      UncommittedChangesCache.instance.changedReposAmong(
        projects.map((project) => project.path),
      );

  @override
  String lineAgeSubtitle(String gitRoot) =>
      LineAgeCache.instance.slocSubtitleForRepoPath(gitRoot) ?? '…';

  @override
  String get fleetLineAgeSubtitle =>
      FlutterLineAge(flutterRoots: flutterRoots).cachedSlocSubtitle();

  @override
  Future<void> loadBeforeProjects() => LineAgeCache.instance.ensureLoaded();

  @override
  List<AgentWork> get agents => _agents;

  @override
  Future<void> refreshCounts(Iterable<WorkbenchProject> projects) async {
    final List<String> folders = projects.mapL((project) => project.path);
    await Future.wait([
      UncommittedChangesCache.instance.refreshAll(folders),
      _refreshAgents(folders.map(gitRootOf).nonNulls.toSet()),
    ]);
  }

  Future<void> _refreshAgents(Set<String> gitRoots) async {
    final AgentsAtWork? agentsAtWork = this.agentsAtWork;
    if (agentsAtWork == null) return;
    _gitRootsSeen.addAll(gitRoots);
    final List<AgentWork> readAgents = (await agentsAtWork.read(_gitRootsSeen))
        .agents;
    if (identical(readAgents, _agents)) return;
    _agents = readAgents;
    _agentListeners.notifyListeners();
  }

  @override
  Future<void> measureLineAge(Iterable<WorkbenchProject> projects) async {
    await Future.wait(
      projects
          .map((project) => gitRootOf(project.path))
          .nonNulls
          .toSet()
          .map(_measureOneRepo),
    );
  }

  Future<void> _measureOneRepo(String gitRoot) async {
    try {
      await LineAgeCache.instance.analyzeOrCached(gitRoot);
    } on LineAgeAnalysisCancelled {
      return;
    } catch (error, stackTrace) {
      // The other repos go on; this one's Line age says it failed.
      _log.warn('Line age failed for $gitRoot', error, stackTrace);
    }
  }

  @override
  RepoWorkingTree workingTreeOf(String gitRoot) => CheckoutWorkingTree(
    gitRoot: gitRoot,
    messageWriter: _writer,
    unfinishedAgents: agents.unfinishedIn(gitRoot),
  );

  @override
  UncommittedDiff folderDiffOf(WorkbenchProject project) => CheckoutFolderDiff(
    gitRoot: gitRootOf(project.path)!,
    folderPath: project.path,
    name: project.name,
  );

  @override
  UncommittedDiff sessionDiffOf(AgentWork agent, SessionRepoDiff repoDiff) =>
      CheckoutSessionDiff(repoDiff: repoDiff);

  @override
  Future<LandedRepo> landedRepo(String repoPath, List<CommitRun> runs) async {
    final String gitRoot = _checkoutOf(repoPath);
    final gitTree = GitWorkingTree.at(gitRoot);
    return LandedRepo(
      gitRoot: gitRoot,
      gitHubPage: await gitTree.gitHubPage,
      commits: [for (final run in runs) ...await gitTree.commitsOf(run)],
      uncommitted: await UncommittedChangesCache.instance.countedNow(gitRoot),
    );
  }

  // A feedback session's copy is a worktree of this checkout, so what it has
  // not landed is here too.
  @override
  Future<DiffImagePreview> landedImage(String repoPath, DiffBlobs blobs) =>
      GitWorkingTree.at(_checkoutOf(repoPath)).imageOfBlobs(blobs);

  String _checkoutOf(String repoPath) {
    final String workspaceFolder = path.dirname(flutterRoots.first);
    final String gitRoot = path.normalize(path.join(workspaceFolder, repoPath));
    // Only a checkout Workbench would find itself: a request cannot name a
    // folder elsewhere.
    final checkouts = FlutterGitRepos(
      flutterRoots: [...flutterRoots, workspaceFolder],
    );
    if (!checkouts.gitRoots.contains(gitRoot)) {
      throw StateError('No checkout of $repoPath on this Mac');
    }
    return gitRoot;
  }

  @override
  LineAgeAnalysis lineAgeOf(String gitRoot) =>
      RepoLineAge(repoPath: gitRoot, repoName: path.basename(gitRoot));

  @override
  LineAgeAnalysis fleetLineAge() => FlutterLineAge(flutterRoots: flutterRoots);
}
