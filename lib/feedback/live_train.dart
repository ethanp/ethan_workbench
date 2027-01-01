import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'inbox_style.dart';
import 'shipping_progress.dart';
import 'shipping_steps.dart';

/// Where a change the factory has is right now: waiting for the release train,
/// on it, or installing.
class const LiveTrain({
  super.key,
  required final ShippingProgress shipping,
  final VoidCallback? onReleaseTrainSelected,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(ELayout.spaceMd),
    decoration: const BoxDecoration(
      color: EColors.surfaceRaised,
      borderRadius: BorderRadius.all(Radius.circular(8)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          shipping.line,
          style: InboxText.rowTitle.copyWith(color: shipping.color),
        ),
        if (shipping.share case final share?) ...[
          ELayout.vSpace.sm,
          LinearProgressIndicator(
            value: share,
            minHeight: 4,
            color: shipping.color,
            backgroundColor: EColors.border,
            borderRadius: ELayout.borderRadiusPill,
          ),
        ],
        for (final detail in shipping.details) ...[
          ELayout.vSpace.xs,
          Text(detail, style: InboxText.meta),
        ],
        if (onReleaseTrainSelected != null && shipping.hasTrainToShow)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: onReleaseTrainSelected,
              child: const Text('Release train ›'),
            ),
          ),
      ],
    ),
  );
}
