import '../projects/workbench_project.dart';
import 'agent_work.dart';

/// Sessions whose finished work waits for others before it can be deployed.
///
/// Each runs `workbench agents <project> --wait`, which asks again every few
/// seconds. A wait is known only from those requests, so one whose command
/// was stopped, or whose session is gone, drops out by itself.
class DeployWaits({final DateTime Function() _now = DateTime.now}) {
  /// Longer than several polls, so that one slow answer does not end a wait.
  static const _forgottenAfter = Duration(seconds: 45);

  final Map<String, _DeployWait> _waits = {};

  /// Notes that [sessionId] is still waiting. Without [project] it waits for
  /// every other session. [builtFolders] are what a deploy of it builds.
  void stillWaiting(
    String sessionId, {
    required WorkbenchProject? project,
    required List<String> builtFolders,
  }) {
    _waits['$sessionId ${project?.projectId}'] = _DeployWait(
      sessionId: sessionId,
      projectName: project?.name,
      builtFolders: builtFolders,
      lastHeard: _now(),
    );
  }

  /// [agents], each with what it waits for. A wait whose last blocker has
  /// finished is over, and is left out.
  List<AgentWork> addTo(List<AgentWork> agents) {
    final DateTime cutoff = _now().subtract(_forgottenAfter);
    _waits.removeWhere((_, wait) => wait.lastHeard.isBefore(cutoff));
    return [
      for (final agent in agents)
        agent.waitingFor([
          for (final wait in _waits.values)
            if (wait.sessionId == agent.sessionId) ?_unmet(wait, agents),
        ]),
    ];
  }

  AgentWait? _unmet(_DeployWait wait, List<AgentWork> agents) {
    final List<AgentWork> blockers = [
      for (final other in agents)
        if (other.blocks(wait.sessionId) &&
            (wait.projectName == null ||
                other.within(wait.builtFolders) != null))
          other,
    ];
    if (blockers.isEmpty) return null;
    return AgentWait(
      projectName: wait.projectName,
      blockers: [
        for (final blocker in blockers)
          WaitBlocker(name: blocker.name, state: blocker.state),
      ],
    );
  }
}

class const _DeployWait({
  required final String sessionId,
  required final String? projectName,
  required final List<String> builtFolders,
  required final DateTime lastHeard,
});
