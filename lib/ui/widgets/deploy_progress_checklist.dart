import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:ethan_ui/ethan_ui.dart';

import '../../deploy/deploy_checklist.dart';
import '../../phone/mac_presence.dart';

/// Live checklist of deploy steps with an elapsed ticker on the active step.
class const DeployProgressChecklist({
  required final List<DeployChecklistItem> items,
}) extends StatefulWidget {
  @override
  State<DeployProgressChecklist> createState() =>
      _DeployProgressChecklistState();
}

class _DeployProgressChecklistState() extends State<DeployProgressChecklist> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _tickElapsedWhileStepActive();
  }

  @override
  void didUpdateWidget(covariant DeployProgressChecklist oldWidget) {
    super.didUpdateWidget(oldWidget);
    _tickElapsedWhileStepActive();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  bool get _hasActiveStep => widget.items.any(
    (item) => item.status == DeployChecklistItemStatus.active,
  );

  void _tickElapsedWhileStepActive() {
    if (!_hasActiveStep) {
      _ticker?.cancel();
      _ticker = null;
      return;
    }
    _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var index = 0; index < widget.items.length; index++) ...[
          if (index > 0) const SizedBox(height: 8),
          _checklistRow(widget.items[index]),
        ],
      ],
    );
  }

  Widget _checklistRow(DeployChecklistItem item) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        _statusIcon(item.status),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            item.label,
            style: EText.body.medium.copyWith(
              color: _labelColor(item.status),
              decoration: item.status == DeployChecklistItemStatus.skipped
                  ? TextDecoration.lineThrough
                  : null,
            ),
          ),
        ),
        if (item.status == DeployChecklistItemStatus.active &&
            item.startedAt != null)
          Text(
            DeployChecklist.formatElapsed(
              MacPresence.timeShown(context).difference(item.startedAt!),
            ),
            style: EText.mono.copyWith(color: _activeColor),
          ),
        if ((item.status == DeployChecklistItemStatus.done ||
                item.status == DeployChecklistItemStatus.failed) &&
            item.startedAt != null &&
            item.finishedAt != null)
          Text(
            DeployChecklist.formatElapsed(
              item.finishedAt!.difference(item.startedAt!),
            ),
            style: EText.caption.copyWith(
              color: item.status == DeployChecklistItemStatus.failed
                  ? EColors.danger
                  : null,
            ),
          ),
      ],
    );
  }

  /// Muted when it is only known to have been active.
  Color get _activeColor =>
      MacPresence.isAway(context) ? EColors.textMuted : EColors.accentGlow;

  Widget _statusIcon(DeployChecklistItemStatus status) {
    return switch (status) {
      DeployChecklistItemStatus.done => const Icon(
        Icons.check_circle_rounded,
        size: 18,
        color: EColors.success,
      ),
      DeployChecklistItemStatus.failed => const Icon(
        Icons.cancel_rounded,
        size: 18,
        color: EColors.danger,
      ),
      DeployChecklistItemStatus.active => Icon(
        Icons.timelapse_rounded,
        size: 18,
        color: _activeColor,
      ),
      DeployChecklistItemStatus.skipped => const Icon(
        Icons.remove_circle_outline_rounded,
        size: 18,
        color: EColors.textMuted,
      ),
      DeployChecklistItemStatus.pending => Icon(
        Icons.radio_button_unchecked_rounded,
        size: 18,
        color: EColors.textMuted.withValues(alpha: 0.7),
      ),
      DeployChecklistItemStatus.unknown => const Icon(
        Icons.help_outline_rounded,
        size: 18,
        color: EColors.textMuted,
      ),
    };
  }

  Color _labelColor(DeployChecklistItemStatus status) => switch (status) {
    DeployChecklistItemStatus.active => EColors.textPrimary,
    DeployChecklistItemStatus.done => EColors.textSecondary,
    DeployChecklistItemStatus.failed => EColors.danger,
    DeployChecklistItemStatus.skipped => EColors.textMuted,
    DeployChecklistItemStatus.pending => EColors.textMuted,
    DeployChecklistItemStatus.unknown => EColors.textMuted,
  };
}
