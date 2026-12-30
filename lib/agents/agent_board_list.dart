import 'dart:math';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../feedback/feedback_status_appearance.dart';
import '../feedback/inbox_style.dart';
import '../projects/project_app_icon_tile.dart';
import 'agent_board.dart';
import 'agent_progress.dart';
import 'agent_work.dart';
import 'session_diff_caption.dart';
import 'timeline_bar.dart';

/// The open sessions, under the app each is changing, on one time axis. Wide,
/// a session's name and its time sit side by side; narrow, the time goes under.
class const AgentBoardList({
  super.key,
  required final AgentBoard board,
  required final ValueChanged<String> onSessionSelected,
  required final VoidCallback onAnswerSelected,
}) extends StatelessWidget {
  static const _sideBySideWidth = 720.0;
  static const _nameWidth = 340.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final bool isSideBySide = constraints.maxWidth >= _sideBySideWidth;
      final DateTime now = DateTime.now();
      final window = TimelineWindow.covering([
        for (final session in board.sessions) session.timelineAt(now),
      ], now: now);
      return InboxPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                ELayout.spaceMd + (isSideBySide ? _nameWidth : 0),
                ELayout.spaceSm,
                ELayout.spaceMd,
                2,
              ),
              child: TimelineAxis(window: window),
            ),
            for (final app in board.apps) ...[
              _appHeading(app),
              for (final session in app.sessions)
                _row(session, window, isSideBySide: isSideBySide),
            ],
          ],
        ),
      );
    },
  );

  Widget _appHeading(BoardApp app) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: ELayout.spaceMd,
      vertical: 6,
    ),
    decoration: const BoxDecoration(
      color: EColors.surface,
      border: Border(
        top: BorderSide(color: EColors.border),
        bottom: BorderSide(color: EColors.border),
      ),
    ),
    child: Row(
      children: [
        ProjectAppIconTile(
          iconPngBytes: app.iconPngBytes,
          size: ELayout.typeSize(20),
        ),
        ELayout.hSpace.sm,
        Text(app.name, style: EText.sectionTitle),
        ELayout.hSpace.md,
        Expanded(
          child: Text(app.installCaption() ?? '', style: InboxText.meta),
        ),
      ],
    ),
  );

  Widget _row(
    BoardSession session,
    TimelineWindow window, {
    required bool isSideBySide,
  }) {
    final Widget bar = TimelineBar(
      timeline: session.timelineAt(window.until),
      window: window,
    );
    return InkWell(
      key: ValueKey(session.agent.sessionId),
      onTap: () => onSessionSelected(session.agent.sessionId),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: ELayout.spaceMd,
          vertical: ELayout.spaceSm,
        ),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: EColors.border)),
        ),
        child: isSideBySide
            ? Row(
                children: [
                  SizedBox(
                    width: _nameWidth,
                    child: Padding(
                      padding: const EdgeInsets.only(right: ELayout.spaceMd),
                      child: _summary(session),
                    ),
                  ),
                  Expanded(child: bar),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [_summary(session), ELayout.vSpace.sm, bar],
              ),
      ),
    );
  }

  Widget _summary(BoardSession session) {
    if (session.standing != SessionStanding.needsYou) return _facts(session);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: _facts(session)),
        ELayout.hSpace.sm,
        TextButton(
          style: inboxButtonStyle(isPrimary: true),
          onPressed: onAnswerSelected,
          child: const Text('Answer'),
        ),
      ],
    );
  }

  Widget _facts(BoardSession session) {
    final AgentWork agent = session.agent;
    final AgentProgress progress = agent.progress;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          session.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: InboxText.rowTitle,
        ),
        Text(_originAndStanding(session), style: InboxText.meta),
        for (final wait in session.waits)
          Text(
            wait.caption,
            style: InboxText.detail.copyWith(color: EColors.accentGlow),
          ),
        SessionDiffCaption(agent: agent, ask: session.ask),
        // A step of the plan says more, and the bar names it.
        if (progress.lastStep case final lastStep?
            when agent.state == AgentState.working &&
                progress.currentStep == null)
          Text(
            'Last: $lastStep · ${progress.lastStepAt!.relativeTimeAgo()}',
            style: InboxText.meta,
          ),
        if (progress.proven.isNotEmpty)
          Text.rich(
            TextSpan(
              children: [
                for (final (index, fact) in progress.proven.indexed) ...[
                  if (index > 0) const TextSpan(text: ' · '),
                  TextSpan(
                    text: fact.captionAt(fact.at.relativeTimeAgo()),
                    style: fact.isFailure
                        ? const TextStyle(color: EColors.danger)
                        : null,
                  ),
                ],
              ],
            ),
            style: InboxText.meta,
          ),
      ],
    );
  }

  /// `Feedback 7c1e04ab · step 3 of 5`.
  String _originAndStanding(BoardSession session) {
    final AgentWork agent = session.agent;
    final AgentProgress progress = agent.progress;
    final ended = agent.stateSince;
    return [
      if (session.ask case final ask?)
        'Feedback ${ask.id.substring(0, min(8, ask.id.length))}'
      else if (agent.feedbackIdStart != null)
        agent.name
      else
        'Started on the Mac',
      if (session.asks.length > 1) '${session.asks.length - 1} more with it',
      if (session.ask case final ask? when ask.status.needsUser)
        ask.status.label.toLowerCase()
      else if (session.standing == SessionStanding.working &&
          progress.currentStep != null)
        'step ${progress.doneStepCount + 1} of ${progress.plan.length}'
      else if (session.standing == SessionStanding.finished && ended != null)
        'finished ${ended.relativeTimeAgo()}'
      else
        session.standing.label,
    ].join(' · ');
  }
}
