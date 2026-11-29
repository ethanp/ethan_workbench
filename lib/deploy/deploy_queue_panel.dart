import 'dart:async';
import 'dart:math' as math;

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/workbench_domain_appearance.dart';
import 'deploy_checklist.dart';
import 'deploy_job.dart';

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

  /// Live deploy or run detail shown under the queue (Mac workbench).
  final Widget? detail,

  /// Closes [detail]; the rail header shows its close button only while
  /// [detail] is open.
  final VoidCallback? onDismissDetail,

  /// Rail title when [detail] is open.
  final String detailTitle = 'Deploy',
  final double width = 260,
}) extends StatefulWidget {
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
      child: widget.detail == null
          ? _queueList(shrinkWrap: false)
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
          padding: EdgeInsets.only(top: index == 0 ? 0 : ELayout.spaceSm),
          child: _QueueJobTile(
            job: job,
            position: index + 1,
            reorderIndex: index,
            onCancel: () => unawaited(widget.onCancelWaiting(job.jobId)),
            cancelTooltip: 'Remove from queue',
          ),
        );
      },
    );
  }

  Widget _queueHeader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.ongoing != null) ...[
          Text('Now', style: EText.cardTitle),
          ELayout.vSpace.sm,
          _QueueJobTile(
            job: widget.ongoing!,
            onActivated: widget.onOpenOngoing,
            onCancel: () => unawaited(widget.onCancelOngoing()),
            cancelTooltip: 'Cancel deploy',
            stageLabel: widget.ongoing!.activeStageLabel,
            remaining: widget.ongoingRemaining,
          ),
          ELayout.vSpace.lg,
        ],
        Text('Up next', style: EText.cardTitle),
        ELayout.vSpace.sm,
        if (widget.waiting.isEmpty && !widget.restartAfterQueue)
          Text('Nothing queued', style: EText.caption),
      ],
    );
  }

  Widget _restartAfterQueueTile() {
    return Padding(
      padding: EdgeInsets.only(
        top: widget.waiting.isEmpty ? 0 : ELayout.spaceSm,
      ),
      child: ESurface(
        kind: ESurfaceKind.tinted,
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
        child: Row(
          children: [
            const Icon(
              Icons.restart_alt_rounded,
              size: 16,
              color: EColors.accentGlow,
            ),
            ELayout.hSpace.sm,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Restart after queue',
                    style: EText.label.medium.copyWith(
                      color: EColors.textPrimary,
                      letterSpacing: 0.2,
                    ),
                  ),
                  Text(
                    'Daemon exits when idle',
                    style: EText.caption.copyWith(
                      fontSize: ELayout.typeSize(11),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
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

class const _QueueJobTile({
  required final DeployJob job,
  final int? position,
  final int? reorderIndex,
  final VoidCallback? onActivated,
  final VoidCallback? onCancel,
  final String cancelTooltip = 'Cancel deploy',
  final String? stageLabel,
  final Duration? remaining,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return ESurface(
      kind: ESurfaceKind.tinted,
      accent: job.platform.accent,
      onActivated: onActivated,
      padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
      child: Row(
        children: [
          Expanded(child: _draggableOrStaticCaption()),
          if (onCancel != null) _cancelButton(),
        ],
      ),
    );
  }

  Widget _draggableOrStaticCaption() {
    final dragIndex = reorderIndex;
    if (dragIndex == null) return _jobCaptionRow();
    return ReorderableDragStartListener(
      index: dragIndex,
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: _jobCaptionRow(leading: _dragHandle()),
      ),
    );
  }

  Widget _dragHandle() {
    return const Tooltip(
      message: 'Drag to reorder',
      child: Icon(
        Icons.drag_handle_rounded,
        size: 18,
        color: EColors.textMuted,
      ),
    );
  }

  Widget _jobCaptionRow({Widget? leading}) {
    return Row(
      children: [
        if (leading != null) ...[
          leading,
          ELayout.hSpace.sm,
        ],
        if (position != null) ...[
          Text(
            '$position',
            style: EText.mono.copyWith(
              color: EColors.textMuted,
              fontSize: ELayout.typeSize(12),
            ),
          ),
          ELayout.hSpace.sm,
        ],
        Expanded(child: _titleAndStatus()),
      ],
    );
  }

  Widget _titleAndStatus() {
    final String? remainingCaption = _wrappingUpOrOverdueCaption(remaining);
    final String? statusCaption = remainingCaption ?? stageLabel;
    if (statusCaption == null) return _titleAndPlatform();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _titleAndPlatform(),
        const SizedBox(height: 2),
        Text(
          statusCaption,
          style: EText.caption.copyWith(
            color: remainingCaption != null ? EColors.accentGlow : null,
            fontSize: ELayout.typeSize(11),
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  Widget _titleAndPlatform() {
    return Row(
      children: [
        Flexible(
          child: Text(
            job.projectName,
            style: EText.label.medium.copyWith(
              color: EColors.textPrimary,
              letterSpacing: 0.2,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 6),
        Icon(job.platform.icon, size: 12, color: job.platform.accent),
        const SizedBox(width: 4),
        Text(
          job.force ? '${job.platform.label} · force' : job.platform.label,
          style: EText.caption.copyWith(fontSize: ELayout.typeSize(11)),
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
        minimumSize: const Size(28, 28),
        padding: const EdgeInsets.all(4),
      ),
      icon: const Icon(Icons.close_rounded, size: 18),
      color: EColors.textMuted,
    );
  }

  String? _wrappingUpOrOverdueCaption(Duration? remaining) {
    if (remaining == null) return null;
    if (remaining > Duration.zero) {
      return '~${DeployChecklist.formatElapsed(remaining)} left';
    }
    // Past the typical wall time — only call it "wrapping up" on late stages.
    final stageId = _activeStageId(job);
    if (stageId == 'installing' ||
        stageId == 'recording' ||
        stageId == 'done') {
      return 'Wrapping up…';
    }
    return 'Taking longer than usual';
  }

  String? _activeStageId(DeployJob job) {
    for (final item in job.checklist) {
      if (item.status == DeployChecklistItemStatus.active) return item.id;
    }
    return null;
  }
}
