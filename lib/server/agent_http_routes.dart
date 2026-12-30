import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../agents/agent_work.dart';
import '../agents/agents_at_work.dart';
import '../agents/deploy_waits.dart';
import '../projects/local_path_dependency_closure.dart';
import '../projects/workbench_project.dart';
import 'json_http.dart';
import 'known_repos.dart';
import 'request_origin.dart';

/// The open Claude Code sessions and their uncommitted changes, read afresh
/// for every request.
class AgentHttpRoutes({
  required final AgentsAtWork agentsAtWork,
  required final KnownRepos knownRepos,
}) {
  final DeployWaits _deployWaits = DeployWaits();

  void mount(Router router) {
    router.get('/agents', _listAgents);
  }

  Future<OpenAgents> readOpenAgents() async {
    await knownRepos.refresh();
    final OpenAgents openAgents = await agentsAtWork.read(knownRepos.gitRoots);
    return OpenAgents(
      agents: _deployWaits.addTo(openAgents.agents),
      recordingProblem: openAgents.recordingProblem,
    );
  }

  /// With `projectId`, only sessions that changed what a deploy of it builds,
  /// its own folder and the local packages it uses, and only those changes.
  ///
  /// With `waiting`, the asking session waits to deploy until the others in the
  /// answer are finished, and is listed as waiting while it keeps asking.
  Future<Response> _listAgents(Request request) async {
    final String? projectId = request.url.queryParameters['projectId'];
    final WorkbenchProject? project = projectId == null
        ? null
        : await knownRepos.projectOf(projectId);
    if (projectId != null && project == null) {
      return jsonError('No such project in a repo: $projectId', status: 404);
    }
    final List<String> builtFolders = [
      if (project != null) ...[
        project.path,
        ...await LocalPathDependencyClosure(project.path).resolve(),
      ],
    ];
    final String? sessionId = RequestOrigin.sessionIdOf(request);
    if (sessionId != null &&
        request.url.queryParameters.containsKey('waiting')) {
      _deployWaits.stillWaiting(
        sessionId,
        project: project,
        builtFolders: builtFolders,
      );
    }
    final OpenAgents openAgents = await readOpenAgents();
    if (project == null) return jsonOk(openAgents.toJson());
    return jsonOk(
      OpenAgents(
        agents: [
          for (final agent in openAgents.agents) ?agent.within(builtFolders),
        ],
        recordingProblem: openAgents.recordingProblem,
      ).toJson(),
    );
  }
}
