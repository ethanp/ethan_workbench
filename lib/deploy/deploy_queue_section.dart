import 'dart:async';
import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../projects/active_deploy_watch.dart';
import 'deploy_checklist.dart';
import 'deploy_duration_estimate.dart';
import 'deploy_job.dart';
import 'now_deploying_card.dart';
import 'restart_after_queue_tile.dart';
import 'waiting_deploy_row.dart';

/// The deploy queue at the top of the Deploys tab: the ongoing deploy, then
/// the ones waiting behind it in order. Sizes to its content, for a page that
/// scrolls.
///
/// [activeDeploy] is owned by the caller, which rebuilds this whenever it
/// reports a change.
class const DeployQueueSection({
  super.key,
  required final ActiveDeployWatch activeDeploy,
  required final Map<String, Uint8List> iconsByProjectId,
  required final ValueChanged<DeployJob> onOngoingSelected,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final DeployJob? ongoing = activeDeploy.ongoing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (ongoing != null) ...[
          _heading('Now'),
          _ongoingCard(context, ongoing),
          ELayout.vSpace.lg,
        ],
        if (activeDeploy.waiting.isNotEmpty) ...[
          _heading('Up next', caption: _waitingAndTimeLeft()),
          _waitingList(context),
          ELayout.vSpace.sm,
        ],
        if (activeDeploy.restartAfterQueue) ...[
          const RestartAfterQueueTile(),
          ELayout.vSpace.lg,
        ],
      ],
    );
  }

  Widget _heading(String title, {String? caption}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: ELayout.spaceSm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(title, style: EText.cardTitle),
          if (caption != null)
            Expanded(
              child: Text(
                caption,
                style: EText.caption,
                textAlign: TextAlign.end,
              ),
            ),
        ],
      ),
    );
  }

  /// `3 waiting · ~4m 10s left`, the time being for the whole queue.
  String _waitingAndTimeLeft() {
    final String waitingCaption = '${activeDeploy.waiting.length} waiting';
    final DeployQueueEstimate? estimate = activeDeploy.queueEstimate;
    if (estimate == null) return waitingCaption;
    return '$waitingCaption · '
        '~${DeployChecklist.formatElapsed(estimate.remaining)}'
        '${estimate.isPartial ? '+' : ''} left';
  }

  Widget _ongoingCard(BuildContext context, DeployJob ongoing) {
    return NowDeployingCard(
      key: ValueKey(ongoing.jobId),
      job: ongoing,
      iconPngBytes: iconsByProjectId[ongoing.projectId],
      remaining: activeDeploy.ongoingRemainingEstimate,
      onActivated: () => onOngoingSelected(ongoing),
      onCancel: () => unawaited(
        _tryAction(
          context,
          activeDeploy.cancelOngoing,
          failureMessage: 'Could not cancel deploy',
        ),
      ),
    );
  }

  Widget _waitingList(BuildContext context) {
    final List<DeployJob> waiting = activeDeploy.waiting;
    final Map<String, Duration> typicalDurations =
        activeDeploy.waitingTypicalDurations;
    return ReorderableListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      padding: EdgeInsets.zero,
      proxyDecorator: (child, index, animation) => child,
      itemCount: waiting.length,
      onReorderItem: (oldIndex, newIndex) {
        if (newIndex == oldIndex) return;
        unawaited(
          _tryAction(
            context,
            () => activeDeploy.reorderWaiting(
              jobId: waiting[oldIndex].jobId,
              toIndex: newIndex,
            ),
            failureMessage: 'Could not reorder queue',
          ),
        );
      },
      itemBuilder: (_, index) {
        final DeployJob job = waiting[index];
        return Padding(
          key: ValueKey(job.jobId),
          padding: const EdgeInsets.only(bottom: ELayout.spaceSm),
          child: WaitingDeployRow(
            job: job,
            position: index + 1,
            reorderIndex: index,
            iconPngBytes: iconsByProjectId[job.projectId],
            typicalDuration: typicalDurations[job.jobId],
            onRemove: () => unawaited(
              _tryAction(
                context,
                () => activeDeploy.cancelWaiting(job.jobId),
                failureMessage: 'Could not remove deploy',
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _tryAction(
    BuildContext context,
    Future<void> Function() action, {
    required String failureMessage,
  }) async {
    try {
      await action();
    } catch (error) {
      if (!context.mounted) return;
      context.textSnackBar('$failureMessage: $error');
    }
  }
}
