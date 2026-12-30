import '../deploy/deploy_job.dart';
import '../projects/workbench_project.dart';
import 'agent_work.dart';

/// Sessions whose finished work waits for others before it can be deployed.
///
/// Some have a deploy held in the queue. Others run
/// `workbench agents <project> --wait`, which asks again every few seconds.
/// Such a wait is known only from those requests, so one whose command was
/// stopped, or whose session is gone, drops out by itself.
class DeployWaits({final DateTime Function() _now = DateTime.now}) {
  /// Longer than several polls, so that one slow answer does not end a wait.
  static const _forgottenAfter = Duration(seconds: 45);

  final Map<String, _DeployWait> _waits = {};

  /// Notes that [sessionId] is still waiting. Without [project] it waits for
  /// every other session. [builtFolders] are what a deploy of it builds.
  /// Returns whether this is where the wait begins.
  bool stillWaiting(
    String sessionId, {
    required WorkbenchProject? project,
    required List<String>? builtFolders,
  }) {
    _forgetStopped();
    final waitKey = '$sessionId ${project?.projectId}';
    final bool begins = !_waits.containsKey(waitKey);
    _waits[waitKey] = _DeployWait(
      sessionId: sessionId,
      projectName: project?.name,
      builtFolders: builtFolders,
      lastHeard: _now(),
    );
    return begins;
  }

  void _forgetStopped() {
    final DateTime cutoff = _now().subtract(_forgottenAfter);
    _waits.removeWhere((_, wait) => wait.lastHeard.isBefore(cutoff));
  }

  /// [agents], each with what it waits for. A wait whose last blocker has
  /// finished is over, and is left out.
  List<AgentWork> addTo(
    List<AgentWork> agents, {
    List<DeployJob> waitingDeploys = const [],
  }) {
    _forgetStopped();
    return [
      for (final agent in agents)
        agent.waitingFor(
          // One caption covers an app held for both the iPhone and the Mac.
          {
            for (final wait in [
              for (final job in waitingDeploys)
                if (job.requestingSessionId == agent.sessionId)
                  ?job.hold?.of(job.projectName),
              for (final wait in _waits.values)
                if (wait.sessionId == agent.sessionId)
                  ?agents.waitOf(
                    wait.sessionId,
                    builtFolders: wait.builtFolders,
                    projectName: wait.projectName,
                  ),
            ])
              wait.caption: wait,
          }.values.toList(),
        ),
    ];
  }
}

class const _DeployWait({
  required final String sessionId,
  required final String? projectName,
  required final List<String>? builtFolders,
  required final DateTime lastHeard,
});
