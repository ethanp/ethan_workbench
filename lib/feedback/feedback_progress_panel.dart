import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'feedback_status_appearance.dart';
import 'inbox_style.dart';
import 'received_feedback.dart';
import 'session_progress.dart';
import 'session_progress_sections.dart';

/// What is being waited for on open feedback: what its session plans, what it
/// has proven so far and what it has said.
class const FeedbackProgressPanel({
  super.key,
  required final ReceivedFeedback feedback,

  /// The item blocking this one, when one does.
  final ReceivedFeedback? blocker,
  required final ValueChanged<String> onBlockerSelected,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final FeedbackProgress? progress = feedback.progress;
    return InboxPanel(
      padding: const EdgeInsets.all(ELayout.spaceMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        // A blocked item's last progress is from a session that has ended.
        children: feedback.block != null
            ? _blocked(feedback.block!)
            : progress == null
            ? [
                if (feedback.designFirstStep case final step?) ...[
                  _designFirstSteps(step),
                  ELayout.vSpace.md,
                ],
                Text(_whatItWaitsFor, style: InboxText.detail),
              ]
            : [
                if (feedback.designFirstStep case final step?) ...[
                  _designFirstSteps(step),
                  ELayout.vSpace.md,
                ],
                ..._sessionSoFar(progress),
              ],
      ),
    );
  }

  List<Widget> _sessionSoFar(FeedbackProgress progress) {
    final bool isStopped = feedback.status == FeedbackStatus.stopped;
    const divider = Divider(height: ELayout.spaceXl, color: EColors.border);
    return [
      // A plan says what it is on; without one, the current action has to.
      if (isStopped || progress.plan.isEmpty) ...[
        Text(
          progress.step,
          style: isStopped
              ? InboxText.rowTitle.copyWith(
                  color: feedback.status.tone.foreground,
                )
              : InboxText.rowTitle,
        ),
        Text(
          isStopped
              ? '${progress.updatedAt.relativeTimeAgo().capitalize}. '
                    'Send a follow-up to have it go on.'
              : 'Updated ${progress.updatedAt.relativeTimeAgo()}',
          style: InboxText.meta,
        ),
        divider,
      ],
      if (progress.plan.isNotEmpty) ...[
        SessionPlanSection(progress: progress, isStopped: isStopped),
        divider,
      ],
      SessionProofSection(progress: progress),
      if (progress.spans.isNotEmpty || progress.diary.isNotEmpty) ...[
        divider,
        SessionDiarySection(
          key: ValueKey(('diary', feedback.id)),
          progress: progress,
          until: isStopped
              ? progress.stoppedAt ?? progress.updatedAt
              : DateTime.now(),
        ),
      ],
    ];
  }

  List<Widget> _blocked(FeedbackBlock block) => [
    if (feedback.designFirstStep case final step?) ...[
      _designFirstSteps(step),
      ELayout.vSpace.md,
    ],
    Text(
      block.isAwaitingReview ? 'Blocked on your review of' : 'Blocked on',
      style: InboxText.rowTitle.copyWith(color: EColors.warning),
    ),
    _blockerLink(block),
    Text(
      [
        block.isAwaitingReview
            ? 'This one starts by itself once that has shipped.'
            : 'That one works in the shared code, so this one starts by itself '
                  'when it is done or waits for you.',
        if (block.aheadCount > 0) '${block.aheadCount} more will go first.',
      ].join(' '),
      style: InboxText.meta,
    ),
  ];

  Widget _blockerLink(FeedbackBlock block) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton(
      onPressed: () => onBlockerSelected(block.blockerId),
      style: TextButton.styleFrom(
        padding: EdgeInsets.zero,
        alignment: Alignment.centerLeft,
      ),
      child: Text(
        blocker?.messageOrScreenshotOnly ?? 'Other feedback',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: InboxText.detail.copyWith(
          color: EColors.accentGlow,
          decoration: TextDecoration.underline,
          decorationColor: EColors.accentGlow,
        ),
      ),
    ),
  );

  String get _whatItWaitsFor {
    return switch (feedback.status) {
      FeedbackStatus.review =>
        feedback.designFirstStep == DesignFirstStep.pick
            ? 'Pick a design under Needs you.'
            : 'Review what was built under Needs you.',
      FeedbackStatus.working =>
        'A session has it, and has not reported a step.',
      FeedbackStatus.stopped => 'No session could begin on it. Send a follow-up to have it tried again.',
      _ => 'Waiting for your Mac to start a Claude session.',
    };
  }

  Widget _designFirstSteps(DesignFirstStep reached) => Row(
    spacing: ELayout.spaceXs,
    children: [
      for (final step in DesignFirstStep.values)
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 3,
                color: step.index <= reached.index
                    ? EColors.accentGlow
                    : EColors.border,
              ),
              ELayout.vSpace.xs,
              Text(
                step.nameAsCapitalizedWords,
                style: step == reached ? InboxText.rowTitle : InboxText.meta,
              ),
            ],
          ),
        ),
    ],
  );
}
