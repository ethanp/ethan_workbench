import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'inbox_style.dart';

/// What is being waited for on open feedback: how far its session has got, what
/// it is doing now and when it last said so.
class const FeedbackProgressPanel({
  super.key,
  required final ReceivedFeedback feedback,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final FeedbackProgress? progress = feedback.progress;
    return InboxPanel(
      padding: const EdgeInsets.all(ELayout.spaceMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: progress == null
            ? [
                Text(
                  feedback.status == FeedbackStatus.waiting
                      ? 'Waiting for a Claude session to start. One is checked '
                            'for every minute, and works one item at a time.'
                      : 'A session has it, and has not reported a step.',
                  style: InboxText.detail,
                ),
              ]
            : [
                _stages(progress.stage),
                ELayout.vSpace.md,
                Text(progress.step, style: InboxText.rowTitle),
                Text(
                  'Updated ${progress.updatedAt.relativeTimeAgo()}',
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

  Widget _stages(FeedbackStage reached) => Row(
    spacing: ELayout.spaceXs,
    children: [
      for (final stage in FeedbackStage.values)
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
