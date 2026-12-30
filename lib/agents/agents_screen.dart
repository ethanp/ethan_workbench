import 'dart:async';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../app_identity.dart';
import '../checks/slow_checks_view.dart';
import '../deploy/deploy_trigger.dart';
import '../phone/deploy_http_client.dart';
import '../phone/server_unreachable_notice.dart';
import '../projects/workbench_project.dart';
import '../ui/failure_card.dart';
import '../ui/verdict_header.dart';
import 'agent_work.dart';
import 'agent_work_list.dart';

/// What are my agents doing? Every Claude Code session open on the Mac, those
/// that need the owner first.
class const AgentsScreen({
  super.key,
  required final DeployTrigger trigger,

  /// Where Fix this on a slow check sends its request.
  required final FeedbackService feedbackService,

  /// Called when the count on the Agents tab changes.
  final ValueChanged<ETabBadge?>? onTabBadgeChanged,

  /// Called to go where a session's question can be answered.
  required final VoidCallback onAnswerSelected,
}) extends StatefulWidget {
  @override
  State<AgentsScreen> createState() => _AgentsScreenState();
}

class _AgentsScreenState() extends State<AgentsScreen> {
  static const _pollInterval = Duration(seconds: 15);

  OpenAgents? _openAgents;
  Object? _loadError;
  List<WorkbenchProject> _projects = const [];
  Timer? _poll;
  ETabBadge? _badge;
  final Set<String> _expandedSessionIds = {};
  bool _showsSlowChecks = false;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(_pollInterval, (_) => unawaited(_load()));
    unawaited(_load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final OpenAgents openAgents = await widget.trigger.fetchOpenAgents();
      if (_projects.isEmpty) await _loadProjects();
      if (!mounted) return;
      setState(() {
        _openAgents = openAgents;
        _loadError = null;
      });
      _reportBadge(openAgents);
    } catch (error) {
      if (!mounted) return;
      if (error is ServerRequestException && error.isUnauthorized) {
        _poll?.cancel();
        await widget.trigger.onUnauthorized?.call();
        return;
      }
      setState(() => _loadError = error);
    }
  }

  /// Sessions are worth showing without app names and icons, so a failure here
  /// is left for the next poll.
  Future<void> _loadProjects() async {
    final List<WorkbenchProject> projects;
    try {
      projects = await widget.trigger.listProjects();
    } catch (_) {
      return;
    }
    if (mounted) setState(() => _projects = projects);
  }

  /// Counts unfinished sessions, or marks in red that the list cannot be
  /// trusted. Questions are already counted on Feedback.
  void _reportBadge(OpenAgents openAgents) {
    final int unfinished = openAgents.agents
        .where((agent) => agent.state.isUnfinished)
        .length;
    final ETabBadge badge = openAgents.recordingProblem == null
        ? ETabBadge(count: unfinished, meaning: ETabBadgeMeaning.inProgress)
        : const ETabBadge(count: 1, meaning: ETabBadgeMeaning.needsAttention);
    if (badge.count == _badge?.count && badge.meaning == _badge?.meaning) {
      return;
    }
    _badge = badge;
    widget.onTabBadgeChanged?.call(badge);
  }

  @override
  Widget build(BuildContext context) {
    return EScaffoldShell(
      contentMaxWidth: _showsSlowChecks
          ? ELayout.sheetMaxWidth
          : ELayout.feedContentMaxWidth,
      appBar: EAppHeader(
        eyebrow: AppIdentity.displayName,
        title: _showsSlowChecks ? 'Slow checks' : 'Agents',
        actions: [
          EIconLabelButton(
            icon: _showsSlowChecks
                ? Icons.smart_toy_rounded
                : Icons.timer_outlined,
            label: _showsSlowChecks ? 'Agents' : 'Slow checks',
            onPressed: () =>
                setState(() => _showsSlowChecks = !_showsSlowChecks),
          ),
        ],
      ),
      body: _showsSlowChecks
          ? SlowChecksView(
              fetchSlowChecks: widget.trigger.fetchSlowChecks,
              feedbackService: widget.feedbackService,
            )
          : _body(),
    );
  }

  Widget _body() {
    final OpenAgents? openAgents = _openAgents;
    if (openAgents == null) {
      if (_loadError == null) {
        return const Center(child: CircularProgressIndicator());
      }
      return ServerLoadFailureView(
        screenName: 'Agents',
        error: _loadError!,
        onRetry: () => unawaited(_load()),
      );
    }
    return EPullToRefresh(
      onRefresh: _load,
      child: EPageScrollView(
        selectable: false,
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _verdict(openAgents.agents),
            if (_loadError != null) ...[
              ELayout.vSpace.sm,
              _problemCard(
                whatFailed: 'Out of date',
                why: 'The Mac did not answer the last check.',
              ),
            ],
            if (openAgents.recordingProblem case final problem?) ...[
              ELayout.vSpace.sm,
              _problemCard(
                whatFailed: 'Changes are not being recorded',
                why: problem,
              ),
            ],
            if (openAgents.agents.isNotEmpty) ...[
              ELayout.vSpace.md,
              AgentWorkList(
                agents: openAgents.agents,
                projects: _projects,
                gitRootOf: widget.trigger.sourceRepos.gitRootOf,
                expandedSessionIds: _expandedSessionIds,
                onSessionSelected: (sessionId) => setState(() {
                  if (!_expandedSessionIds.remove(sessionId)) {
                    _expandedSessionIds.add(sessionId);
                  }
                }),
                onAnswerSelected: widget.onAnswerSelected,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _verdict(List<AgentWork> agents) {
    int countIn(AgentState state) =>
        agents.where((agent) => agent.state == state).length;
    final int waiting = countIn(AgentState.waitingForAnswer);
    final int working = agents
        .where(
          (agent) =>
              agent.state == AgentState.working && !agent.isWaitingToShip,
        )
        .length;
    final int waitingToShip = agents
        .where((agent) => agent.isWaitingToShip)
        .length;
    final String openCount = [
      if (waitingToShip > 0) '$waitingToShip waiting to ship',
      agents.length == 1
          ? '1 session open on the Mac'
          : '${agents.length} sessions open on the Mac',
    ].join(' · ');
    if (waiting > 0) {
      return VerdictHeader(
        icon: Icons.question_mark_rounded,
        tone: EStatusTone.warning,
        verdict: waiting == 1
            ? '1 agent needs you'
            : '$waiting agents need you',
        caption: working == 0 ? openCount : '$working working · $openCount',
      );
    }
    if (working > 0) {
      return VerdictHeader(
        icon: Icons.edit_rounded,
        tone: EStatusTone.accent,
        verdict: working == 1 ? '1 agent working' : '$working agents working',
        caption: openCount,
      );
    }
    return VerdictHeader(
      icon: Icons.check_rounded,
      tone: EStatusTone.muted,
      verdict: 'No agent at work',
      caption: openCount,
    );
  }

  Widget _problemCard({required String whatFailed, required String why}) =>
      FailureCard(
        icon: Icon(
          Icons.visibility_off_rounded,
          size: ELayout.typeSize(20),
          color: EColors.danger,
        ),
        whatFailed: whatFailed,
        why: why,
      );
}
