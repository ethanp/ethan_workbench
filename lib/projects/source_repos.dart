import '../agents/agent_work.dart';
import '../commit/file_diff.dart';
import '../commit/landed_repo.dart';
import '../commit/repo_working_tree.dart';
import '../commit/uncommitted_change_counts.dart';
import '../line_age/line_age_analysis.dart';
import 'workbench_project.dart';

/// The git repos behind the project list, for its SOURCE column, Commit all
/// and Line age. The checkouts are on this Mac or, for the phone, behind the
/// Mac's service. Notifies when a count or size it returned has changed.
///
/// A repo is named by its git root on the Mac, which is only ever a key here:
/// the phone cannot open it.
abstract interface class SourceRepos() {
  void addListener(void Function() listener);

  void removeListener(void Function() listener);

  /// The git root holding [projectPath], or null when it is in no repo.
  String? gitRootOf(String projectPath);

  /// The whole repo's uncommitted lines; null until counted.
  UncommittedChangeCounts? repoCounts(String gitRoot);

  /// Uncommitted lines under [project]'s own folder; null until counted.
  UncommittedChangeCounts? folderCounts(WorkbenchProject project);

  /// The Mac's open Claude Code sessions and their uncommitted changes in any
  /// repo, as of the last [refreshCounts]; those still unfinished first.
  List<AgentWork> get agents;

  /// Repos of [projects] with uncommitted changes, each once, by name.
  List<String> changedReposAmong(Iterable<WorkbenchProject> projects);

  /// The repo's size (`10.8k`), or why there is none.
  String lineAgeSubtitle(String gitRoot);

  /// Every Flutter repo's size together.
  String get fleetLineAgeSubtitle;

  /// Loads what can be known before the project list has: sizes stored on this
  /// Mac, or on the phone every repo, so the list opens already grouped.
  Future<void> loadBeforeProjects();

  /// Recounts the repos of [projects], and asks again who is changing them. The
  /// phone asks the Mac about every repo it knows, whichever [projects] are
  /// given.
  Future<void> refreshCounts(Iterable<WorkbenchProject> projects);

  /// Brings the line age of every repo of [projects] up to date.
  Future<void> measureLineAge(Iterable<WorkbenchProject> projects);

  RepoWorkingTree workingTreeOf(String gitRoot);

  UncommittedDiff folderDiffOf(WorkbenchProject project);

  /// What [agent] changed in the repo of [repoDiff].
  UncommittedDiff sessionDiffOf(AgentWork agent, SessionRepoDiff repoDiff);

  /// What the Mac's checkout of [repoPath] (under `Active/`, such as
  /// `Flutter/ethan_ui`) says of the commits in [runs]. Also answers for a
  /// shared package the project list does not show, and after it [lineAgeOf]
  /// does too. Throws when the Mac has no such checkout or cannot be reached.
  Future<LandedRepo> landedRepo(String repoPath, List<CommitRun> runs);

  /// The picture a feedback's diff names by [blobs], read from the Mac's
  /// checkout of [repoPath] (as for [landedRepo]). Throws when the Mac no
  /// longer has it or cannot be reached.
  Future<DiffImagePreview> landedImage(String repoPath, DiffBlobs blobs);

  LineAgeAnalysis lineAgeOf(String gitRoot);

  LineAgeAnalysis fleetLineAge();
}
