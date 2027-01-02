import 'dart:convert';

import '../agents/agent_work.dart';
import 'workbench_daemon_client.dart';

/// `workbench agents`: what each open Claude Code session has changed, and
/// whether it is done.
class AgentCommands({
  required final WorkbenchDaemonClient daemonClient,
  required final void Function(String line) writeLine,

  /// The session this command runs in, which never waits for itself; null
  /// outside one.
  required final String? ownSessionId,
  final Duration pollInterval = const Duration(seconds: 10),
}) {
  static const _usage = 'Usage: workbench agents [projectId] [--wait]';
  static const _maxFilesListed = 12;

  Future<void> run(List<String> arguments) async {
    final List<String> projectIds = [
      for (final argument in arguments)
        if (!argument.startsWith('--')) argument,
    ];
    final Set<String> flags = {
      for (final argument in arguments)
        if (argument.startsWith('--')) argument,
    };
    if (projectIds.length > 1 || flags.difference({'--wait'}).isNotEmpty) {
      throw const CommandFailure(_usage);
    }
    final String? projectId = projectIds.firstOrNull;
    if (flags.contains('--wait')) {
      await _waitUntilOthersFinish(projectId);
    } else {
      await list(projectId: projectId);
    }
  }

  /// With [projectId], only sessions that changed what a deploy of it builds.
  Future<void> list({String? projectId}) async {
    final OpenAgents openAgents = await _read(projectId);
    if (openAgents.recordingProblem case final problem?) {
      writeLine('Changes are not being recorded, so some may be missing here:');
      writeLine('  $problem');
    }
    for (final notes in openAgents.incompleteNotes) {
      writeLine('${notes.caption} [${notes.sessionId}]');
    }
    if (openAgents.agents.isEmpty) {
      writeLine(
        projectId == null
            ? 'no session is open'
            : 'no open session has uncommitted changes in $projectId',
      );
      return;
    }
    for (final agent in openAgents.agents) {
      final String own = agent.sessionId == ownSessionId
          ? ' (this session)'
          : '';
      writeLine(
        '${agent.name}$own: ${agent.state.label}, ${agent.changesCaption} '
        '[${agent.sessionId}]',
      );
      if (agent.progress.planCaption(
            isFinished: agent.state == AgentState.finished,
          )
          case final caption?) {
        writeLine('  $caption');
      }
      for (final fact in agent.progress.proven) {
        final String toTheMinute = '${fact.at.toLocal()}'.substring(0, 16);
        writeLine('  ${fact.captionAt('at $toTheMinute')}');
      }
      for (final wait in agent.waits) {
        writeLine('  ${wait.caption}');
      }
      for (final file in agent.changedFiles.take(_maxFilesListed)) {
        writeLine('  $file');
      }
      final int unlisted = agent.changedFiles.length - _maxFilesListed;
      if (unlisted > 0) writeLine('  and $unlisted more');
    }
  }

  Future<void> _waitUntilOthersFinish(String? projectId) async {
    String? lastReported;
    while (true) {
      final OpenAgents openAgents = await _read(projectId, isWaiting: true);
      if (openAgents.recordingProblem case final problem?) {
        throw CommandFailure(
          'Cannot tell whether other sessions have finished, because their '
          'changes are not being recorded. $problem',
        );
      }
      final List<AgentWork> unfinished = [
        for (final agent in openAgents.agents)
          if (agent.blocks(ownSessionId ?? '')) agent,
      ];
      if (unfinished.isEmpty) {
        if (openAgents.reasonOthersMayBeUnfinished(ownSessionId)
            case final reason?) {
          throw CommandFailure(
            'Cannot tell whether other sessions have finished. $reason',
          );
        }
        writeLine('no other session is changing ${projectId ?? 'any repo'}');
        return;
      }
      final String report = [
        for (final agent in unfinished) '${agent.name} (${agent.state.label})',
      ].join(', ');
      if (report != lastReported) writeLine('waiting for $report');
      lastReported = report;
      await Future<void>.delayed(pollInterval);
    }
  }

  /// [isWaiting] shows this session as waiting to deploy, for as long as it
  /// keeps asking.
  Future<OpenAgents> _read(String? projectId, {bool isWaiting = false}) async {
    final uri = Uri(
      path: '/agents',
      queryParameters: {
        'projectId': ?projectId,
        if (isWaiting) 'waiting': 'true',
      },
    );
    final response = await daemonClient.getPolling('$uri', onRetry: writeLine);
    return OpenAgents.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }
}
