import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../agents/agent_work.dart';
import '../agents/agents_at_work.dart';
import '../agents/deploy_holds.dart';
import '../agents/deploy_waits.dart';
import '../agents/feedback_session_plans.dart';
import '../deploy/deploy_job.dart';
import '../projects/workbench_project.dart';
import '../plans/implementation_plan.dart';
import '../plans/implementation_plan_store.dart';
import '../session_starter/served_feedback.dart';
import 'json_http.dart';
import 'known_repos.dart';
import 'request_origin.dart';

/// The open Claude Code sessions and their uncommitted changes.
class AgentHttpRoutes({
  required final AgentsAtWork agentsAtWork,
  required final FeedbackSessionPlans feedbackPlans,
  required final KnownRepos knownRepos,
  required final List<DeployJob> Function() waitingDeploys,
}) {
  final ImplementationPlanStore _plans = ImplementationPlanStore.onThisMac();

  Future<List<ImplementationPlan>> readPlans() => _plans.list();

  final DeployWaits _deployWaits = DeployWaits();

  void mount(Router router) {
    router
      ..get('/agents', _listAgents)
      ..get('/plans', (_) async => jsonOk({'plans': await readPlans()}))
      ..post('/plans/events', _recordPlanEvent);
  }

  Future<Response> _recordPlanEvent(Request request) async {
    try {
      final event = jsonDecode(await request.readAsString());
      if (event is! Map<String, dynamic>) {
        return jsonError('Expected a plan event object.', status: 400);
      }
      await _plans.apply(event);
      return jsonOk({'ok': true});
    } on PlanConflict catch (error) {
      return jsonError(error.message, status: 409);
    } on FormatException catch (error) {
      return jsonError(error.message, status: 400);
    } on TypeError {
      return jsonError('Invalid plan event field type.', status: 400);
    }
  }

  Future<OpenAgents>? _openAgentsUnderWay;

  /// Callers that arrive while a reading is under way get that one. A reading
  /// runs git in every repo, and polls that each start their own pile up faster
  /// than they finish, until the daemon has no file descriptors left.
  Future<OpenAgents> readOpenAgents() => _openAgentsUnderWay ??= _readAfresh()
      .whenComplete(() => _openAgentsUnderWay = null);

  Future<OpenAgents> _readAfresh() async {
    await knownRepos.refresh();
    // Asked while git is read, so that it adds no time when it answers.
    final Future<List<ServedFeedback>?> openFeedback = feedbackPlans.read();
    final OpenAgents openAgents = await agentsAtWork.read(
      knownRepos.gitRoots,
      withDiffs: true,
    );
    return openAgents.withAgents(
      _deployWaits.addTo(
        feedbackPlans.addTo(openAgents.agents, await openFeedback),
        waitingDeploys: waitingDeploys(),
      ),
    );
  }

  /// With `projectId`, only sessions that changed what a deploy of it builds,
  /// its own folder and the local packages it uses, and only those changes.
  /// Sessions whose notes cannot all be read are named either way.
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
    final List<String>? builtFolders = project == null
        ? null
        : await DeployHolds.builtFolders(project);
    final String? sessionId = RequestOrigin.sessionIdOf(request);
    if (sessionId != null &&
        request.url.queryParameters.containsKey('waiting')) {
      final bool begins = _deployWaits.stillWaiting(
        sessionId,
        project: project,
        builtFolders: builtFolders,
      );
      if (begins) {
        await agentsAtWork.deployRequests.note(
          sessionId,
          builtFolders: builtFolders,
        );
      }
    }
    final OpenAgents openAgents = await readOpenAgents();
    if (builtFolders == null) return jsonOk(openAgents.toJson());
    return jsonOk(
      openAgents.withAgents([
        for (final agent in openAgents.agents) ?agent.within(builtFolders),
      ]).toJson(),
    );
  }
}
