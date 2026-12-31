import 'dart:math';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../factory/feedback_stages.dart';
import '../feedback/feedback_before_after.dart';
import '../feedback/feedback_conversation_panel.dart';
import '../feedback/feedback_progress_panel.dart';
import '../feedback/feedback_result_panel.dart';
import '../feedback/feedback_status.dart';
import '../feedback/feedback_status_appearance.dart';
import '../feedback/inbox_style.dart';
import '../feedback/question_picture.dart';
import '../feedback/received_feedback.dart';
import '../feedback/session_progress_sections.dart';
import '../projects/source_repos.dart';
import '../projects/workbench_project.dart';
import 'agent_board.dart';
import 'session_changes.dart';

/// One session in full: what was asked of it, with the screenshot, how far it
/// is, and what it has changed. Opens over the board, or on a narrow screen as
/// its own, and follows the board's polls.
class const AgentSessionCard({
  super.key,
  required final ValueListenable<AgentBoard> board,
  required final String sessionId,
  required final FeedbackService feedbackService,
  required final SourceRepos sourceRepos,
  required final Future<List<WorkbenchProject>> Function() listProjects,
}) extends StatefulWidget {
  /// Below this the card is a screen of its own.
  static const _overBoardWidth = 720.0;

  Future<void> show(BuildContext context) {
    if (MediaQuery.sizeOf(context).width < _overBoardWidth) {
      return Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => Scaffold(
            backgroundColor: EColors.background,
            body: SafeArea(child: this),
          ),
        ),
      );
    }
    return showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: EColors.background,
        insetPadding: const EdgeInsets.all(ELayout.spaceXl),
        shape: const RoundedRectangleBorder(
          borderRadius: ELayout.borderRadiusMd,
          side: BorderSide(color: EColors.accentDeep),
        ),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1040),
          child: this,
        ),
      ),
    );
  }

  @override
  State<AgentSessionCard> createState() => _AgentSessionCardState();
}

class _AgentSessionCardState() extends State<AgentSessionCard> {
  static const _sideBySideWidth = 760.0;

  /// The linked item opened from this card; null for the session's own ask.
  String? _selectedFeedbackId;

  /// Fetched once each, though the card rebuilds on every poll.
  final Map<String, List<QuestionPictureShown>> _picturesByFeedback = {};

  late final FeedbackBeforeAfters _beforeAfters = FeedbackBeforeAfters(
    widget.feedbackService,
  );

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.board,
    builder: (context, board, _) {
      final BoardSession? session = board.sessionWithId(widget.sessionId);
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(session),
          if (session != null)
            Flexible(
              child: EPageScrollView(
                padding: const EdgeInsets.all(ELayout.spaceMd),
                child: _body(session),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.all(ELayout.spaceLg),
              child: Text('This session has closed.', style: InboxText.meta),
            ),
        ],
      );
    },
  );

  ReceivedFeedback? _shownAsk(BoardSession session) =>
      session.asks
          .where((feedback) => feedback.id == _selectedFeedbackId)
          .firstOrNull ??
      session.ask;

  Widget _heading(BoardSession? session) {
    final ReceivedFeedback? ask = session == null ? null : _shownAsk(session);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        ELayout.spaceLg,
        ELayout.spaceMd,
        ELayout.spaceSm,
        0,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ask?.headline ?? session?.title ?? 'Session',
                  style: EText.sectionTitle,
                ),
                if (ask != null)
                  Text(
                    '${ask.app} feedback · ${ask.platformName} · '
                    '${ask.id.substring(0, min(8, ask.id.length))}',
                    style: InboxText.meta,
                  )
                else if (session != null)
                  Text('Started on the Mac', style: InboxText.meta),
                if (ask != null) ...[
                  ELayout.vSpace.xs,
                  FeedbackFixButtons(
                    feedback: ask,
                    service: widget.feedbackService,
                    beforeAfter: _beforeAfters.of(ask),
                    sourceRepos: widget.sourceRepos,
                    listProjects: widget.listProjects,
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            tooltip: 'Close',
            visualDensity: VisualDensity.compact,
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }

  Widget _body(BoardSession session) => LayoutBuilder(
    builder: (context, constraints) {
      final ReceivedFeedback? ask = _shownAsk(session);
      final Widget changes = SessionChanges(
        agent: session.agent,
        sourceRepos: widget.sourceRepos,
      );
      if (ask == null) {
        return _stacked([?_plan(session), changes]);
      }
      // Once resolved, its work is on main: show that, and what the session
      // has changed only while some of it is still uncommitted.
      final bool isResolved = ask.status == FeedbackStatus.resolved;
      final bool hasProgress =
          !isResolved || ask.progress != null || ask.designFirstStep != null;
      final List<Widget> work = [
        if (isResolved) FeedbackResultPanel(feedback: ask),
        if (!isResolved || session.agent.repoDiffs.isNotEmpty) changes,
      ];
      final Widget progress = FeedbackProgressPanel(
        key: ValueKey(('progress', ask.id)),
        feedback: ask,
        // Without the Mac's test runs: the panel names no stage, and only
        // needs to know whether the factory has it.
        stage: FeedbackStages(
          feedback: session.asks,
          testRuns: const [],
        ).stageOf(ask),
        service: widget.feedbackService,
        sessionmate: session.asks
            .where((other) => other.id == ask.sharedSession?.feedbackId)
            .firstOrNull,
        onFeedbackSelected: (feedbackId) =>
            setState(() => _selectedFeedbackId = feedbackId),
      );
      final Widget conversation = FeedbackConversationPanel(
        key: ValueKey(('conversation', ask.id)),
        feedback: ask,
        service: widget.feedbackService,
      );
      // Design reviews lay their pictures out across the whole width.
      if (constraints.maxWidth < _sideBySideWidth ||
          ask.designFirstStep != null) {
        return _stacked([
          if (!isResolved) progress,
          ...work,
          if (isResolved && hasProgress) progress,
          _asked(ask),
          conversation,
        ]);
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: _stacked([_asked(ask), conversation])),
          ELayout.hSpace.md,
          Expanded(
            child: _stacked([
              if (!isResolved) progress,
              ...work,
              if (isResolved && hasProgress) progress,
            ]),
          ),
        ],
      );
    },
  );

  Widget _stacked(List<Widget> panels) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (index, panel) in panels.indexed) ...[
        if (index > 0) ELayout.vSpace.md,
        panel,
      ],
    ],
  );

  /// The user's own words, marks and pictures.
  Widget _asked(ReceivedFeedback ask) {
    final List<QuestionPictureShown> pictures = _picturesByFeedback[ask.id] ??=
        QuestionPictureShown.sentWith(ask, widget.feedbackService);
    return InboxPanel(
      padding: const EdgeInsets.all(ELayout.spaceMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('You asked', style: InboxText.sectionLabel),
          if (ask.message.isNotEmpty)
            Text(ask.message, style: InboxText.detail),
          if (ask.markNotes.isNotEmpty) MarkNotes(notes: ask.markNotes),
          for (final (index, picture) in pictures.indexed) ...[
            ELayout.vSpace.sm,
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 360),
              child: InkWell(
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (_) => QuestionPictureViewer(
                    pictures: pictures,
                    startingAt: index,
                  ),
                ),
                child: QuestionPictureImage(picture: picture),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// A session not started on feedback shows its plan from this Mac's notes.
  Widget? _plan(BoardSession session) {
    if (session.agent.progress.plan.isEmpty) return null;
    return InboxPanel(
      padding: const EdgeInsets.all(ELayout.spaceMd),
      child: SessionPlanSection(
        plan: session.agent.progress.plan,
        beganAt: session.agent.progress.planBeganAt,
        isStopped: !session.agent.state.isUnfinished,
        isOver: false,
      ),
    );
  }
}
