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
import '../feedback/inbox_style.dart';
import '../plans/implementation_plans_view.dart';
import '../mac_status/mac_status_kind.dart';
import '../phone/mac_presence.dart';
import '../phone/server_unreachable_notice.dart';
import '../projects/workbench_project.dart';
import '../ui/failure_card.dart';
import '../ui/verdict_header.dart';
import 'agent_board.dart';
import 'agent_board_list.dart';
import 'agent_session_card.dart';
import 'agent_work.dart';

const _log = ELogger('AgentsScreen');

/// What else is changing my apps? The Claude Code sessions on the Mac that
/// Feedback does not show, those that need the owner first.
class const AgentsScreen({
  super.key,
  required final DeployTrigger trigger,

  /// Says what each feedback session was asked, and is where Fix this on a
  /// slow check sends its request.
  required final FeedbackService feedbackService,

  /// Called when the count on the Agents tab changes.
  final ValueChanged<ETabBadge?>? onTabBadgeChanged,

  /// Called to go to Feedback, which shows the sessions started on feedback and
  /// is where every question is answered.
  required final VoidCallback onFeedbackSelected,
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
  StreamSubscription<void>? _statusChanges;
  ETabBadge? _badge;
  bool _showsSlowChecks = false;

  @override
  void initState() {
    super.initState();
    _statusChanges = widget.trigger.statusUpdates
        .changes({
          MacStatusKind.agents,
          MacStatusKind.projects,
        }, pollEvery: _pollInterval)
        .listen((_) => unawaited(_load()));
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_statusChanges?.cancel());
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
      setState(() => _loadError = error);
    }
  }

  /// Sessions are worth showing without app names and icons, so a failure here
  /// is left for the next poll. Read again each minute, for what each app has
  /// installed.
  Future<void> _loadProjects() async {
    // The Mac's own list is dear to make; the synced one is only read.
    if (_projectsLoadedAt case final loadedAt?
        when widget.trigger.statusUpdates.readsFromMac &&
            DateTime.now().difference(loadedAt) < const Duration(minutes: 1)) {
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

  /// Counts unfinished listed sessions, or marks in red that the list cannot be
  /// trusted. Questions are already counted on Feedback.
  void _reportBadge(OpenAgents openAgents) {
    final int unfinished = openAgents.agents
        .where((agent) => agent.isListedInAgents && agent.state.isUnfinished)
        .length;
    final bool mayMissChanges =
        openAgents.recordingProblem != null ||
        openAgents.incompleteNotes.any((notes) => notes.lacksChanges);
    final ETabBadge badge = mayMissChanges
        ? const ETabBadge(count: 1, meaning: ETabBadgeMeaning.needsAttention)
        : ETabBadge(count: unfinished, meaning: ETabBadgeMeaning.inProgress);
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
              statusUpdates: widget.trigger.statusUpdates,
              feedbackService: widget.feedbackService,
            )
          : ShowsMacStatus(
              statusUpdates: widget.trigger.statusUpdates,
              kinds: const {MacStatusKind.agents},
              child: _body(),
            ),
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
      onRefresh: () async {
        await widget.trigger.statusUpdates.refresh({MacStatusKind.agents});
        await _load();
      },
      child: EPageScrollView(
        selectable: false,
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Counts what is listed below.
            _verdict([
              for (final app in _board.value.listedApps)
                for (final session in app.sessions) session.agent,
            ], onFeedbackCount: _unlistedFeedbackSessionCount(openAgents)),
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
            for (final notes in openAgents.incompleteNotes) ...[
              ELayout.vSpace.sm,
              _problemCard(
                whatFailed: 'Notes cannot be read',
                why: notes.captionNaming(
                  _board.value.sessionWithId(notes.sessionId)?.title ??
                      notes.sessionName,
                ),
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
            if (_unlistedFeedbackSessionCount(openAgents) case final count
                when count > 0) ...[
              ELayout.vSpace.sm,
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  style: inboxButtonStyle(),
                  onPressed: widget.onFeedbackSelected,
                  icon: const Icon(Icons.inbox_rounded, size: 16),
                  label: Text(
                    count == 1
                        ? '1 agent on feedback'
                        : '$count agents on feedback',
                  ),
                ),
              ),
            ],
            ValueListenableBuilder(
              valueListenable: _board,
              builder: (context, board, _) => board.listedApps.isEmpty
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(top: ELayout.spaceMd),
                      child: AgentBoardList(
                        board: board,
                        onSessionSelected: _showSession,
                        onFeedbackSelected: widget.onFeedbackSelected,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  /// Sessions at work that only Feedback shows.
  int _unlistedFeedbackSessionCount(OpenAgents openAgents) => openAgents.agents
      .where((agent) => !agent.isListedInAgents && agent.state.isUnfinished)
      .length;

  void _showSession(String sessionId) => unawaited(
    AgentSessionCard(
      board: _board,
      sessionId: sessionId,
      feedbackService: widget.feedbackService,
      sourceRepos: widget.trigger.sourceRepos,
      listProjects: widget.trigger.listProjects,
    ).show(context),
  );

  Widget _verdict(List<AgentWork> listed, {required int onFeedbackCount}) {
    final int waiting = listed
        .where((agent) => agent.state == AgentState.waitingForAnswer)
        .length;
    final int working = listed
        .where(
          (agent) =>
              agent.state == AgentState.working && !agent.isWaitingToShip,
        )
        .length;
    final int waitingToShip = listed
        .where((agent) => agent.isWaitingToShip)
        .length;
    final int uncommitted = listed
        .where((agent) => agent.changedFiles.isNotEmpty)
        .length;
    final String counts = [
      if (waiting > 0 && working > 0) '$working working',
      if (waitingToShip > 0) '$waitingToShip waiting to ship',
      if (uncommitted > 0) '$uncommitted with uncommitted changes',
    ].join(' · ');
    final String caption = counts.isEmpty ? 'No uncommitted changes' : counts;
    if (MacPresence.isAway(context) && waiting + working > 0) {
      return VerdictHeader(
        icon: Icons.history_rounded,
        tone: EStatusTone.muted,
        verdict: waiting > 0
            ? (waiting == 1
                  ? '1 agent needed you'
                  : '$waiting agents needed you')
            : (working == 1
                  ? '1 agent was working'
                  : '$working agents were working'),
        caption: caption,
      );
    }
    if (waiting > 0) {
      return VerdictHeader(
        icon: Icons.question_mark_rounded,
        tone: EStatusTone.warning,
        verdict: waiting == 1
            ? '1 agent needs you'
            : '$waiting agents need you',
        caption: caption,
      );
    }
    if (working > 0) {
      return VerdictHeader(
        icon: Icons.edit_rounded,
        tone: EStatusTone.accent,
        verdict: working == 1 ? '1 agent working' : '$working agents working',
        caption: caption,
      );
    }
    return VerdictHeader(
      icon: Icons.check_rounded,
      tone: EStatusTone.muted,
      verdict: onFeedbackCount == 0
          ? 'No agent at work'
          : 'No other agent at work',
      caption: caption,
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
