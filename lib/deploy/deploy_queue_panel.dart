import 'dart:async';
import 'dart:math' as math;

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/workbench_domain_appearance.dart';
import 'deploy_checklist.dart';
import 'deploy_duration_estimate.dart';
import 'deploy_job.dart';
import 'deploy_queue_summary.dart';
import 'restart_after_queue_tile.dart';

/// Right-rail queue: active deploy + FIFO wait list (+ optional detail).
///
/// With a detail open, the queue section is content-sized by default
/// (and again whenever a new wait-queue job is enqueued). The queue/detail
/// split can still be resized by dragging the handle between them.
class const DeployQueuePanel({
  super.key,
  required final DeployJob? ongoing,
  required final List<DeployJob> waiting,
  final bool restartAfterQueue = false,
  required final VoidCallback onOpenOngoing,
  required final Future<void> Function() onCancelOngoing,
  required final Future<void> Function(String jobId) onCancelWaiting,
  required final Future<void> Function({
    required String jobId,
    required int toIndex,
  })
  onReorderWaiting,

  /// Estimated time left for [ongoing] vs typical successful runs.
  final Duration? ongoingRemaining,

  /// Time left for the whole queue; null when no queued deploy has an estimate.
  final DeployQueueEstimate? queueEstimate,

  /// Typical run time of each waiting job by job id; jobs with no baseline
  /// are absent.
  final Map<String, Duration> waitingTypicalDurations = const {},

  /// Live deploy or run detail shown under the queue (Mac workbench).
  final Widget? detail,

  /// Closes [detail]; the rail header shows its close button only while
  /// [detail] is open.
  final VoidCallback? onDismissDetail,

  /// Folds the panel to its title bar; its header shows the button when set.
  final VoidCallback? onFold,

  /// Without a [detail], takes only the height the queue needs (up to the
  /// incoming maximum), so a section under it gets the rest.
  final bool heightFitsContent = false,

  /// Rail title when [detail] is open.
  final String detailTitle = 'Deploy',
  final double width = queueOnlyWidth,
}) extends StatefulWidget {
  /// Narrowest the queue reads well at, without a [detail].
  static const queueOnlyWidth = 260.0;

  @override
  State<DeployQueuePanel> createState() => _DeployQueuePanelState();
}

class _DeployQueuePanelState() extends State<DeployQueuePanel> {
  static const _queueMinHeight = 48.0;
  static const _detailMinHeight = 160.0;

  /// Null until the split handle is first dragged; queue stays content-sized.
  /// Cleared again when a new wait-queue job is enqueued so the split just-fits.
  double? _draggedQueueHeight;
  double _maxQueueHeight = 220.0;
  final _queueSectionKey = GlobalKey();

  @override
  void didUpdateWidget(covariant DeployQueuePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_hasNewWaitingJob(oldWidget.waiting, widget.waiting) ||
        (!oldWidget.restartAfterQueue && widget.restartAfterQueue)) {
      _draggedQueueHeight = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ESidePanel(
      title: widget.detail == null ? 'Queue' : widget.detailTitle,
      width: widget.width,
      onDismiss: widget.detail == null ? null : widget.onDismissDetail,
      onFold: widget.onFold,
      heightFitsContent: widget.heightFitsContent && widget.detail == null,
      child: widget.detail == null
          ? _queueList(shrinkWrap: widget.heightFitsContent)
          : _queueAndDetailSplit(),
    );
  }

  Widget _queueAndDetailSplit() {
    return LayoutBuilder(
      builder: (context, constraints) {
        _maxQueueHeight = math.max(
          _queueMinHeight,
          constraints.maxHeight - _detailMinHeight,
        );
        final draggedQueueHeight = _draggedQueueHeight?.clamp(
          _queueMinHeight,
          _maxQueueHeight,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (draggedQueueHeight != null)
              SizedBox(
                key: _queueSectionKey,
                height: draggedQueueHeight,
                child: _queueList(shrinkWrap: false),
              )
            else
              ConstrainedBox(
                key: _queueSectionKey,
                constraints: BoxConstraints(maxHeight: _maxQueueHeight),
                child: _queueList(shrinkWrap: true),
              ),
            _splitDragHandle(),
            Expanded(child: widget.detail!),
          ],
        );
      },
    );
  }

  bool _hasNewWaitingJob(
    List<DeployJob> previousWaiting,
    List<DeployJob> nextWaiting,
  ) {
    final previousJobIds = {for (final job in previousWaiting) job.jobId};
    for (final job in nextWaiting) {
      if (!previousJobIds.contains(job.jobId)) return true;
    }
    return false;
  }

  Widget _splitDragHandle() {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeUpDown,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragStart: _startSplitDrag,
        onVerticalDragUpdate: _updateSplitDrag,
        child: SizedBox(
          height: 11,
          child: Stack(
            alignment: Alignment.center,
            children: [
              const Divider(height: 1),
              Container(
                width: 32,
                height: 4,
                decoration: BoxDecoration(
                  color: EColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _startSplitDrag(DragStartDetails details) {
    final queueSectionBox =
        _queueSectionKey.currentContext?.findRenderObject() as RenderBox?;
    if (queueSectionBox == null) return;
    setState(() => _draggedQueueHeight = queueSectionBox.size.height);
  }

  void _updateSplitDrag(DragUpdateDetails details) {
    final queueHeight = _draggedQueueHeight;
    if (queueHeight == null) return;
    setState(() {
      _draggedQueueHeight = (queueHeight + details.delta.dy).clamp(
        _queueMinHeight,
        _maxQueueHeight,
      );
    });
  }

  Widget _queueList({required bool shrinkWrap}) {
    return ReorderableListView.builder(
      shrinkWrap: shrinkWrap,
      buildDefaultDragHandles: false,
      padding: const EdgeInsets.fromLTRB(
        ELayout.spaceMd,
        0,
        ELayout.spaceMd,
        ELayout.spaceLg,
      ),
      header: _queueHeader(),
      footer: widget.restartAfterQueue ? _restartAfterQueueTile() : null,
      itemCount: widget.waiting.length,
      onReorderItem: _reorderWaiting,
      itemBuilder: (context, index) {
        final job = widget.waiting[index];
        return Padding(
          key: ValueKey(job.jobId),
          padding: EdgeInsets.only(top: index == 0 ? 0 : 2),
          child: _QueueJobRow(
            job: job,
            reorderIndex: index,
            onCancel: () => unawaited(widget.onCancelWaiting(job.jobId)),
            cancelTooltip: 'Remove from queue',
            typicalDuration: widget.waitingTypicalDurations[job.jobId],
          ),
        );
      },
    );
  }

  Widget _queueHeader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DeployQueueSummary(
          ongoing: widget.ongoing,
          waiting: widget.waiting,
          queueEstimate: widget.queueEstimate,
        ),
        ELayout.vSpace.sm,
        if (widget.ongoing != null) ...[
          _QueueJobRow(
            job: widget.ongoing!,
            onActivated: widget.onOpenOngoing,
            onCancel: () => unawaited(widget.onCancelOngoing()),
            cancelTooltip: 'Cancel deploy',
            stageLabel: widget.ongoing!.activeStageLabel,
            remaining: widget.ongoingRemaining,
          ),
          ELayout.vSpace.sm,
        ],
      ],
    );
  }

  Widget _restartAfterQueueTile() {
    return Padding(
      padding: EdgeInsets.only(
        top: widget.waiting.isEmpty ? 0 : ELayout.spaceSm,
      ),
      child: const RestartAfterQueueTile(),
    );
  }

  void _reorderWaiting(int oldIndex, int newIndex) {
    if (newIndex == oldIndex) return;
    unawaited(
      widget.onReorderWaiting(
        jobId: widget.waiting[oldIndex].jobId,
        toIndex: newIndex,
      ),
    );
  }
}

class const _QueueJobRow({
  required final DeployJob job,
  final int? reorderIndex,
  final VoidCallback? onActivated,
  final VoidCallback? onCancel,
  final String cancelTooltip = 'Cancel deploy',
  final String? stageLabel,
  final Duration? remaining,

  /// Typical run time of a waiting job, shown as its estimate.
  final Duration? typicalDuration,
}) extends StatelessWidget {
  bool get _isRunning => job.status.isActiveRunner;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: _isRunning ? job.platform.accentSoft : EColors.surfaceInset,
      shape: RoundedRectangleBorder(
        borderRadius: ELayout.borderRadiusSm,
        side: BorderSide(
          color: _isRunning
              ? job.platform.accent.withValues(alpha: 0.7)
              : EColors.border,
        ),
      ),
      child: InkWell(
        borderRadius: ELayout.borderRadiusSm,
        onTap: onActivated,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 7, 2, 7),
          child: Row(
            children: [
              Expanded(child: _draggableOrStaticCaption()),
              if (onCancel != null) _cancelButton(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _draggableOrStaticCaption() {
    final int? dragIndex = reorderIndex;
    if (dragIndex == null) return _jobCaptionRow();
    return ReorderableDragStartListener(
      index: dragIndex,
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: _jobCaptionRow(),
      ),
    );
  }

  Widget _jobCaptionRow() {
    return Row(
      children: [
        _statusPie(),
        ELayout.hSpace.sm,
        _projectTile(),
        ELayout.hSpace.sm,
        Expanded(child: _titleAndStatus()),
        ELayout.hSpace.sm,
        Text(
          job.force ? '${job.platform.label} · force' : job.platform.label,
          style: EText.caption.copyWith(
            color: job.platform.accent,
            fontSize: ELayout.typeSize(11),
          ),
        ),
      ],
    );
  }

  Widget _statusPie() {
    if (!_isRunning) {
      return Container(
        width: 14,
        height: 14,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: EColors.textMuted, width: 1.5),
        ),
      );
    }
    if (job.checklistFraction == null) {
      return Icon(
        Icons.play_arrow_rounded,
        size: 14,
        color: job.platform.accent,
        semanticLabel: job.status.pillLabel,
      );
    }
    return SizedBox(
      width: 14,
      height: 14,
      child: CircularProgressIndicator(
        value: job.checklistFraction,
        strokeWidth: 2,
        color: job.platform.accent,
        backgroundColor: EColors.surfaceInset,
      ),
    );
  }

  Widget _projectTile() {
    return Container(
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: job.projectColor,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        job.projectName.substring(0, 1),
        style: EText.label.medium.copyWith(color: EColors.textPrimary),
      ),
    );
  }

  Widget _titleAndStatus() {
    final String? remainingCaption = job.timeLeftCaption(remaining);
    final Duration? typical = typicalDuration;
    final String? statusCaption =
        remainingCaption ??
        stageLabel ??
        (typical == null ? null : '~${DeployChecklist.formatElapsed(typical)}');
    final Widget projectName = Text(
      job.projectName,
      style: EText.label.medium.copyWith(
        color: EColors.textPrimary,
        letterSpacing: 0.2,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    if (statusCaption == null) return projectName;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        projectName,
        Text(
          statusCaption,
          style: EText.mono.copyWith(
            color: remainingCaption != null
                ? EColors.accentGlow
                : EColors.textTertiary,
            fontSize: ELayout.typeSize(11),
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  Widget _cancelButton() {
    return IconButton(
      tooltip: cancelTooltip,
      onPressed: onCancel,
      visualDensity: VisualDensity.compact,
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        minimumSize: const Size(24, 24),
        padding: const EdgeInsets.all(2),
      ),
      icon: const Icon(Icons.close_rounded, size: 16),
      color: EColors.textMuted,
    );
  }
}
