import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'deploy_checklist.dart';
import 'deploy_duration_estimate.dart';
import 'deploy_job.dart';

/// Queue status, waiting count, and the estimated time to drain it.
class const DeployQueueSummary({
  super.key,
  required final DeployJob? ongoing,
  required final List<DeployJob> waiting,
  required final DeployQueueEstimate? queueEstimate,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: ELayout.spaceSm,
    children: [
      Text(ongoing == null ? 'Idle' : 'Deploying', style: EText.cardTitle),
      Text.rich(_waitingAndTimeLeftCaption(), style: EText.caption),
    ],
  );

  TextSpan _waitingAndTimeLeftCaption() {
    final String waitingCaption = waiting.isEmpty
        ? 'Nothing waiting'
        : '${waiting.length} waiting';
    final DeployQueueEstimate? estimate = queueEstimate;
    if (estimate == null) return TextSpan(text: waitingCaption);
    final String plus = estimate.isPartial ? '+' : '';
    return TextSpan(
      text: '$waitingCaption · ',
      children: [
        TextSpan(
          text:
              '~${DeployChecklist.formatElapsed(estimate.remaining)}$plus left',
          style: EText.mono.copyWith(
            color: EColors.accentGlow,
            fontSize: ELayout.typeSize(12),
          ),
        ),
      ],
    );
  }
}
