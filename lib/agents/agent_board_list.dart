import 'dart:math';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../feedback/inbox_style.dart';
import '../phone/mac_presence.dart';
import '../projects/project_app_icon_tile.dart';
import 'agent_board.dart';
import 'agent_progress.dart';
import 'agent_work.dart';
import 'session_diff_caption.dart';

/// The listed sessions, under the app each is changing.
class const AgentBoardList({
  super.key,
  required final AgentBoard board,
  required final ValueChanged<String> onSessionSelected,
  required final VoidCallback onFeedbackSelected,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => InboxPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final app in board.listedApps) ...[
          _appHeading(app),
          for (final session in app.sessions)
            _row(session, isLastKnown: MacPresence.isAway(context)),
        ],
      ],
    ),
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

  /// [isLastKnown] when it may have gone on or ended since, the Mac being away.
  Widget _row(BoardSession session, {required bool isLastKnown}) => InkWell(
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
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: _facts(session, isLastKnown: isLastKnown)),
          if (session.standing == SessionStanding.needsYou) ...[
            ELayout.hSpace.sm,
            TextButton(
              style: inboxButtonStyle(isPrimary: true),
              onPressed: onFeedbackSelected,
              child: const Text('Answer'),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _facts(BoardSession session, {required bool isLastKnown}) {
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
        Text(
          _originAndStanding(session, isLastKnown: isLastKnown),
          style: InboxText.meta,
        ),
        for (final wait in session.waits)
          Text(
            wait.caption,
            style: InboxText.detail.copyWith(color: EColors.accentGlow),
          ),
        SessionDiffCaption(agent: agent, ask: session.ask),
        // A step of the plan says more than the last command does.
        if (progress.currentStep case final currentStep?
            when session.standing == SessionStanding.working)
          Text(currentStep.title, style: InboxText.meta)
        else if (progress.lastStep case final lastStep?
            when agent.state == AgentState.working)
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

  /// `Feedback 7c1e04ab · step 3 of 5`, or for a session started by hand only
  /// how it stands.
  String _originAndStanding(BoardSession session, {required bool isLastKnown}) {
    final AgentWork agent = session.agent;
    final AgentProgress progress = agent.progress;
    final ended = agent.stateSince;
    return [
      if (session.ask case final ask?)
        'Feedback ${ask.id.substring(0, min(8, ask.id.length))}',
      if (session.asks.length > 1) '${session.asks.length - 1} more with it',
      if (session.ask case final ask? when ask.status.needsUser)
        ask.status.needsUserLabel!.toLowerCase()
      else if (session.standing == SessionStanding.working &&
          progress.currentStep != null)
        '${isLastKnown ? 'was on ' : ''}step ${progress.doneStepCount + 1} of ${progress.plan.length}'
      else if (session.standing == SessionStanding.finished && ended != null)
        'finished ${ended.relativeTimeAgo()}'
      else
        isLastKnown && agent.state.isUnfinished
            ? 'was ${session.standing.label.toLowerCase()}'
            : session.standing.label,
    ].join(' · ');
  }
}
