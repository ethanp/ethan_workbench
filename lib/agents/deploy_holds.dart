import '../line_age/line_age_analyzer.dart';
import '../projects/local_path_dependency_closure.dart';
import '../projects/workbench_project.dart';
import 'agent_work.dart';
import 'agents_at_work.dart';

/// Which unfinished sessions a session's deploy has to wait for. A deploy
/// builds what is in the folder, so it would put in their half-done work too.
class DeployHolds({required final AgentsAtWork agentsAtWork}) {
  /// [sessionId] asks to deploy [project], so its own changes there are done.
  Future<void> noteRequest(String sessionId, WorkbenchProject project) async =>
      agentsAtWork.deployRequests.note(
        sessionId,
        builtFolders: await builtFolders(project),
      );

  /// Null when nobody else is changing what a deploy of [project] builds.
  /// Throws [CannotTellWhoIsUnfinished].
  Future<AgentWait?> holdOn(String sessionId, WorkbenchProject project) async {
    final List<String> folders = await builtFolders(project);
    final OpenAgents openAgents = await agentsAtWork.read({
      for (final folder in folders) ?LineAgeAnalyzer.findGitRoot(folder),
    });
    if (openAgents.recordingProblem case final problem?) {
      throw CannotTellWhoIsUnfinished(problem);
    }
    final AgentWait? wait = openAgents.agents.waitOf(
      sessionId,
      builtFolders: folders,
    );
    if (wait != null) return wait;
    if (openAgents.reasonOthersMayBeUnfinished(sessionId) case final reason?) {
      throw CannotTellWhoIsUnfinished(reason);
    }
    return null;
  }

  /// What a deploy of [project] builds: its own folder and the local packages
  /// it uses.
  static Future<List<String>> builtFolders(WorkbenchProject project) async => [
    project.path,
    ...await LocalPathDependencyClosure(project.path).resolve(),
  ];
}

class const CannotTellWhoIsUnfinished(final String reason)
    implements Exception {
  @override
  String toString() => reason;
}
