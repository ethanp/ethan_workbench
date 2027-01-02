import 'dart:async';
import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../phone/mac_presence.dart';
import '../projects/project_app_icon_tile.dart';
import '../ui/workbench_domain_appearance.dart';
import 'deploy_checklist.dart';
import 'deploy_job.dart';

/// The deploy running now: app, live elapsed time, a segment per deploy step,
/// and the step it is on. Tapping opens the build log. With the Mac away it is
/// the deploy that was running, dimmed and with the time it had taken.
class const NowDeployingCard({
  super.key,
  required final DeployJob job,
  required final Uint8List? iconPngBytes,

  /// Estimated time left vs typical successful runs; null without a baseline.
  required final Duration? remaining,
  required final VoidCallback onActivated,
  required final VoidCallback onCancel,
}) extends StatefulWidget {
  @override
  State<NowDeployingCard> createState() => _NowDeployingCardState();
}

class _NowDeployingCardState() extends State<NowDeployingCard> {
  late final Timer _elapsedTicker;

  @override
  void initState() {
    super.initState();
    _elapsedTicker = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _elapsedTicker.cancel();
    super.dispose();
  }

  /// In the color of the platform, unless it may not run any more.
  Color get _accent => MacPresence.isAway(context)
      ? EColors.textMuted
      : widget.job.platform.accent;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: ELayout.borderRadiusXl,
        boxShadow: [
          BoxShadow(
            color: _accent.withValues(alpha: 0.22),
            blurRadius: 28,
            spreadRadius: -4,
          ),
        ],
      ),
      child: ESurface(
        kind: ESurfaceKind.tinted,
        accent: _accent,
        borderRadius: ELayout.borderRadiusXl,
        onActivated: widget.onActivated,
        padding: const EdgeInsets.all(ELayout.spaceLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _appAndStatus(),
            ELayout.vSpace.lg,
            _elapsedAndTimeLeft(),
            ELayout.vSpace.md,
            _stepSegments(),
            ELayout.vSpace.sm,
            _currentStep(),
            ELayout.vSpace.sm,
            NeedsMac(child: _cancelAction()),
          ],
        ),
      ),
    );
  }

  Widget _appAndStatus() {
    return Row(
      children: [
        ProjectAppIconTile(iconPngBytes: widget.iconPngBytes, size: 52),
        ELayout.hSpace.lg,
        Expanded(child: _nameAndTarget()),
        ELayout.hSpace.md,
        if (MacPresence.isAway(context))
          const EStatusChip(label: 'Was deploying', tone: EStatusTone.muted)
        else
          EStatusChip(
            label: widget.job.status.pillLabel,
            tone: widget.job.status.statusTone,
          ),
      ],
    );
  }

  Widget _nameAndTarget() {
    final DeployJob job = widget.job;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(job.projectName, style: EText.projectName, maxLines: 1),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(job.platform.icon, color: job.platform.accent, size: 14),
            ELayout.hSpace.sm,
            Text(
              job.force ? '${job.platform.label} · force' : job.platform.label,
              style: EText.caption,
            ),
          ],
        ),
      ],
    );
  }

  Widget _elapsedAndTimeLeft() {
    final Duration elapsed = MacPresence.timeShown(context)
        .difference(widget.job.runStartedAt);
    final String? timeLeft = MacPresence.isAway(context)
        ? null
        : widget.job.timeLeftCaption(widget.remaining);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          elapsed.formattedElapsed,
          style: EText.monoEmphasis.copyWith(
            fontSize: ELayout.typeSize(34),
            color: EColors.textPrimary,
            fontWeight: FontWeight.w300,
          ),
        ),
        ELayout.hSpace.md,
        if (timeLeft != null)
          Expanded(
            child: Text(
              timeLeft,
              style: EText.caption.copyWith(color: EColors.accentGlow),
              textAlign: TextAlign.end,
            ),
          ),
      ],
    );
  }

  Widget _stepSegments() {
    final List<DeployChecklistItem> checklist = widget.job.checklist;
    if (checklist.isEmpty) {
      return ClipRRect(
        borderRadius: ELayout.borderRadiusPill,
        child: LinearProgressIndicator(
          value: 0,
          minHeight: 5,
          color: _accent,
          backgroundColor: EColors.surfaceRaised,
        ),
      );
    }
    return Row(
      children: [
        for (var index = 0; index < checklist.length; index++)
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(left: index == 0 ? 0 : 4),
              child: _stepSegment(checklist[index]),
            ),
          ),
      ],
    );
  }

  Widget _stepSegment(DeployChecklistItem step) {
    final Color accent = _accent;
    final bool isActive = step.status == DeployChecklistItemStatus.active;
    final Color color = switch (step.status) {
      DeployChecklistItemStatus.done => accent.withValues(alpha: 0.55),
      DeployChecklistItemStatus.active => accent,
      DeployChecklistItemStatus.failed => EColors.danger,
      DeployChecklistItemStatus.skipped => EColors.borderStrong,
      DeployChecklistItemStatus.pending ||
      DeployChecklistItemStatus.unknown => EColors.surfaceRaised,
    };
    return AnimatedContainer(
      duration: EMotion.fast,
      curve: EMotion.curve,
      height: 5,
      decoration: BoxDecoration(
        color: color,
        borderRadius: ELayout.borderRadiusPill,
        boxShadow: isActive
            ? [BoxShadow(color: accent.withValues(alpha: 0.6), blurRadius: 8)]
            : null,
      ),
    );
  }

  Widget _currentStep() {
    final DeployJob job = widget.job;
    final int stepsFinished = job.checklist
        .where(
          (step) =>
              step.status == DeployChecklistItemStatus.done ||
              step.status == DeployChecklistItemStatus.skipped,
        )
        .length;
    return Row(
      children: [
        Expanded(
          child: Text(
            job.activeStageLabel ?? 'Preparing',
            style: EText.body.medium.copyWith(color: EColors.textPrimary),
          ),
        ),
        if (job.checklist.isNotEmpty) ...[
          ELayout.hSpace.md,
          Text(
            'Step ${stepsFinished + 1} of ${job.checklist.length}',
            style: EText.caption,
          ),
        ],
      ],
    );
  }

  Widget _cancelAction() {
    return Align(
      alignment: Alignment.centerRight,
      child: TextButton.icon(
        onPressed: widget.onCancel,
        icon: const Icon(Icons.close_rounded, size: 16),
        label: const Text('Cancel deploy'),
        style: TextButton.styleFrom(
          foregroundColor: EColors.danger,
          visualDensity: VisualDensity.compact,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      ),
    );
  }
}
