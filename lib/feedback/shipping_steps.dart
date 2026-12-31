import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../factory/factory_pipeline.dart';
import '../factory/factory_style.dart';
import 'inbox_style.dart';
import 'shipping_progress.dart';

extension ShippingProgressColor on ShippingProgress {
  /// That of the Factory stage its status chip names.
  Color get color {
    if (isSentBack) return EColors.danger;
    return step == ShippingStep.install
        ? PipelineStage.deploying.color
        : PipelineStage.merging.color;
  }
}

/// Where a change the factory has is, in a list: one line and a thin bar.
class const ShippingLine({
  super.key,
  required final ShippingProgress shipping,
  final Widget? trailing,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          spacing: ELayout.spaceSm,
          children: [
            Flexible(
              child: Text(
                shipping.line,
                style: InboxText.meta.copyWith(color: shipping.color),
              ),
            ),
            ?trailing,
          ],
        ),
        if (shipping.share case final share?)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: ELayout.spaceXs),
            child: LinearProgressIndicator(
              value: share,
              minHeight: 3,
              color: shipping.color,
              backgroundColor: EColors.border,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
      ],
    );
  }
}

/// The factory's steps for one change, the current one opened up.
class const ShippingSteps({
  super.key,
  required final ShippingProgress shipping,
  final VoidCallback? onReleaseTrainSelected,
}) extends StatelessWidget {
  static const _dotSize = 9.0;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          shipping.line,
          style: InboxText.rowTitle.copyWith(color: shipping.color),
        ),
        ELayout.vSpace.sm,
        for (final step in ShippingStep.values) _step(step),
        if (onReleaseTrainSelected != null && shipping.hasTrainToShow)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: onReleaseTrainSelected,
              child: const Text('Release train ›'),
            ),
          ),
      ],
    );
  }

  Widget _step(ShippingStep step) {
    final bool isCurrent = step == shipping.step;
    final bool isDone = step.index < shipping.step.index;
    final Color marker = isCurrent
        ? shipping.color
        : isDone
        ? EColors.success
        : EColors.border;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: _dotSize,
            child: Column(
              children: [
                const SizedBox(height: 4),
                Container(
                  width: _dotSize,
                  height: _dotSize,
                  decoration: BoxDecoration(
                    color: marker,
                    shape: BoxShape.circle,
                  ),
                ),
                if (step != ShippingStep.values.last)
                  Expanded(
                    child: Container(
                      width: 2,
                      color: isDone ? EColors.success : EColors.border,
                    ),
                  ),
              ],
            ),
          ),
          ELayout.hSpace.sm,
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: ELayout.spaceSm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    step.title,
                    style: isCurrent || isDone
                        ? InboxText.detail
                        : InboxText.meta,
                  ),
                  if (step == ShippingStep.handedOver)
                    if (shipping.handedOverAt case final handedOverAt?)
                      Text(
                        handedOverAt.relativeTimeAgo().capitalize,
                        style: InboxText.meta,
                      ),
                  if (isCurrent)
                    for (final detail in shipping.details)
                      Text(detail, style: InboxText.meta),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
