import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'feedback_status_appearance.dart';
import 'inbox_style.dart';

/// What is being waited for on open feedback: how far its session has got, what
/// it is doing now and when it last said so.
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
    final bool isStopped = feedback.status == FeedbackStatus.stopped;
    return InboxPanel(
      padding: const EdgeInsets.all(ELayout.spaceMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        // A blocked item's last progress is from a session that has ended.
        children: feedback.block != null
            ? _blocked(feedback.block!)
            : progress == null
            ? [
                if (feedback.designFirstStep != null) ...[
                  _stages(),
                  ELayout.vSpace.md,
                ],
                Text(_whatItWaitsFor, style: InboxText.detail),
              ]
            : [
                _stages(),
                ELayout.vSpace.md,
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
                if (progress.note != null) ...[
                  ELayout.vSpace.sm,
                  SelectableText(progress.note!, style: InboxText.detail),
                ],
              ],
      ),
    );
  }

  List<Widget> _blocked(FeedbackBlock block) => [
    if (feedback.designFirstStep != null) ...[_stages(), ELayout.vSpace.md],
    Text(
      block.isAwaitingReview ? 'Blocked on your review of' : 'Blocked on',
      style: InboxText.rowTitle.copyWith(color: EColors.warning),
    ),
    _blockerLink(block),
    Text(
      [
        block.isAwaitingReview
            ? 'This one starts by itself once that has shipped.'
            : 'One item is worked on at a time. This one starts by itself '
                  'when that is done or waits for you.',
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
      _ => 'A Claude session starts on it within a minute.',
    };
  }

  Widget _stages() {
    final DesignFirstStep? step = feedback.designFirstStep;
    return step == null
        ? _stageBars(FeedbackStage.values, feedback.progress!.stage)
        : _stageBars(DesignFirstStep.values, step);
  }

  Widget _stageBars(List<Enum> stages, Enum reached) => Row(
    spacing: ELayout.spaceXs,
    children: [
      for (final stage in stages)
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 3,
                color: stage.index <= reached.index
                    ? EColors.accentGlow
                    : EColors.border,
              ),
              ELayout.vSpace.xs,
              Text(
                stage.nameAsCapitalizedWords,
                style: stage == reached ? InboxText.rowTitle : InboxText.meta,
              ),
            ],
          ),
        ),
    ],
  );
}
