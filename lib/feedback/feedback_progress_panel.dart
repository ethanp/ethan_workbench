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
                if (feedback.designFirstStep != null) ...[
                  _stages(),
                  ELayout.vSpace.md,
                ],
                Text(_whatItWaitsFor, style: InboxText.detail),
              ]
            : [
                _stages(),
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

  String get _whatItWaitsFor {
    if (feedback.status == FeedbackStatus.waiting) {
      return 'Waiting for a Claude session to start. One is checked for every '
          'minute, and works one item at a time.';
    }
    return switch (feedback.designFirstStep) {
      DesignFirstStep.pick => 'Pick a design under Needs you.',
      DesignFirstStep.review => 'Review what was built under Needs you.',
      DesignFirstStep.build || DesignFirstStep.ship =>
        'A session goes on from your answer. One is checked for every minute.',
      DesignFirstStep.design ||
      null => 'A session has it, and has not reported a step.',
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
