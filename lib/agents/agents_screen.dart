import 'dart:async';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../app_identity.dart';
import '../checks/slow_checks_view.dart';
import '../deploy/deploy_trigger.dart';
import '../feedback/received_feedback.dart';
import '../feedback/feedback_reading.dart';
import '../phone/deploy_http_client.dart';
import '../plans/implementation_plans_view.dart';
import '../phone/server_unreachable_notice.dart';
import '../projects/workbench_project.dart';
import '../ui/failure_card.dart';
import '../ui/verdict_header.dart';
import 'agent_board.dart';
import 'agent_board_list.dart';
import 'agent_session_card.dart';
import 'agent_work.dart';

const _log = ELogger('AgentsScreen');

/// What are my agents doing? Every Claude Code session open on the Mac, those
/// that need the owner first.
class const AgentsScreen({
  super.key,
  required final DeployTrigger trigger,

  /// Says what each feedback session was asked, and is where Fix this on a
  /// slow check sends its request.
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
  DateTime? _projectsLoadedAt;
  List<ReceivedFeedback> _feedback = const [];

  /// Whether the last load of feedback failed, leaving sessions under their
  /// titles or with what was last heard.
  bool _isFeedbackOutOfDate = false;
  bool _showsPlans = false;

  /// Also what a session's open card follows.
  final ValueNotifier<AgentBoard> _board = ValueNotifier(const AgentBoard([]));
  Timer? _poll;
  ETabBadge? _badge;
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
    _board.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final OpenAgents openAgents = await widget.trigger.fetchOpenAgents();
      await Future.wait([_loadProjects(), _loadFeedback(openAgents)]);
      if (!mounted) return;
      setState(() {
        _openAgents = openAgents;
        _loadError = null;
      });
      _board.value = AgentBoard.of(
        agents: openAgents.agents,
        projects: _projects,
        gitRootOf: widget.trigger.sourceRepos.gitRootOf,
        feedback: _feedback,
      );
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
  /// is left for the next poll. Read again each minute, for what each app has
  /// installed.
  Future<void> _loadProjects() async {
    if (_projectsLoadedAt case final loadedAt?
        when DateTime.now().difference(loadedAt) < const Duration(minutes: 1)) {
      return;
    }
    try {
      _projects = await widget.trigger.listProjects();
      _projectsLoadedAt = DateTime.now();
    } catch (error) {
      _log.log('Could not list projects: $error');
    }
  }

  /// Asked only while a session is on feedback: the home server is elsewhere,
  /// and the Mac's sessions show without it.
  Future<void> _loadFeedback(OpenAgents openAgents) async {
    if (openAgents.agents.every((agent) => agent.feedbackIdStart == null)) {
      _isFeedbackOutOfDate = false;
      return;
    }
    try {
      _feedback = await widget.feedbackService.fetchReceived();
      _isFeedbackOutOfDate = false;
    } catch (error, stackTrace) {
      _log.warn('Could not load feedback', error, stackTrace);
      _isFeedbackOutOfDate = true;
    }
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
      contentMaxWidth: ELayout.sheetMaxWidth,
      appBar: EAppHeader(
        eyebrow: AppIdentity.displayName,
        title: _showsPlans
            ? 'Plans'
            : (_showsSlowChecks ? 'Slow checks' : 'Agents'),
        actions: [
          if (widget.trigger.fetchPlans != null && !_showsSlowChecks)
            EIconLabelButton(
              icon: _showsPlans ? Icons.smart_toy_rounded : Icons.list_alt,
              label: _showsPlans ? 'Agents' : 'Plans',
              onPressed: () => setState(() => _showsPlans = !_showsPlans),
            ),
          if (!_showsPlans)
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
      body: _showsPlans
          ? ImplementationPlansView(
              fetchPlans: widget.trigger.fetchPlans!,
              trigger: widget.trigger,
              openSession: _showSession,
              hasSession: (id) =>
                  _openAgents?.agents.any((agent) => agent.sessionId == id) ??
                  false,
            )
          : _showsSlowChecks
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
            // Counts what is listed below.
            _verdict([
              for (final session in _board.value.sessions) session.agent,
            ]),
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
            if (_isFeedbackOutOfDate) ...[
              ELayout.vSpace.sm,
              _problemCard(
                whatFailed: 'Feedback not loaded',
                why:
                    'The home server did not answer, so what sessions were '
                    'asked may be missing.',
              ),
            ],
            if (openAgents.agents.isNotEmpty) ...[
              ELayout.vSpace.md,
              ValueListenableBuilder(
                valueListenable: _board,
                builder: (context, board, _) => AgentBoardList(
                  board: board,
                  onSessionSelected: _showSession,
                  onAnswerSelected: widget.onAnswerSelected,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _showSession(String sessionId) => unawaited(
    AgentSessionCard(
      board: _board,
      sessionId: sessionId,
      feedbackService: widget.feedbackService,
      sourceRepos: widget.trigger.sourceRepos,
      listProjects: widget.trigger.listProjects,
    ).show(context),
  );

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
