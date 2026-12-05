import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/workbench_domain_appearance.dart';
import 'deploy_checklist.dart';
import 'deploy_duration_estimate.dart';
import 'deploy_job.dart';

/// The whole deploy queue as one line: a segment per job, platform-colored,
/// in run order. The running job's segment is wider and fills as its
/// checklist completes.
class const DeployQueueStrip({
  super.key,
  required final DeployJob? ongoing,
  required final List<DeployJob> waiting,
  required final DeployQueueEstimate? queueEstimate,
}) extends StatelessWidget {
  static const _segmentHeight = 8.0;
  static const _segmentGap = 2.0;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _headline(),
        const SizedBox(height: 8),
        if (ongoing != null || waiting.isNotEmpty) _segments(),
      ],
    );
  }

  Widget _headline() {
    return Row(
      children: [
        Flexible(
          child: Text(
            ongoing == null ? 'Idle' : 'Deploying',
            style: EText.cardTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        ELayout.hSpace.sm,
        Expanded(
          child: Text.rich(
            _waitingAndTimeLeftCaption(),
            style: EText.caption,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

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

  Widget _segments() {
    return Row(
      children: [
        if (ongoing != null)
          Expanded(flex: 3, child: _runningSegment(ongoing!)),
        for (final job in waiting)
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.only(left: _segmentGap),
              child: _segment(color: job.platform.accent),
            ),
          ),
      ],
    );
  }

  Widget _runningSegment(DeployJob job) {
    return Stack(
      children: [
        _segment(color: job.platform.accent.withValues(alpha: 0.3)),
        FractionallySizedBox(
          widthFactor: job.checklistFraction ?? 0.08,
          child: _segment(color: job.platform.accent),
        ),
      ],
    );
  }

  Widget _segment({required Color color}) {
    return Container(
      height: _segmentHeight,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(3),
      ),
    );
  }
}
