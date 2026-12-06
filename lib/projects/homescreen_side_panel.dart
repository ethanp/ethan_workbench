import 'dart:math' as math;

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../deploy/deploy_job.dart';
import '../deploy/deploy_queue_panel.dart';
import '../deploy/deploy_trigger.dart';
import '../deploy/job_screen.dart';
import '../run/local_run_controls.dart';
import '../run/local_run_key.dart';
import '../run/local_run_registry.dart';
import '../run/local_run_screen.dart';
import '../run/local_run_switcher.dart';
import '../ui/workbench_domain_appearance.dart';
import 'active_deploy_watch.dart';
import 'homescreen_side_panel_selection.dart';

/// The homescreen's side panel: the deploy queue (a job's log under it)
/// above the run being watched. A queue alone takes only the height it
/// needs over an open run; a folded section is its title bar, and its
/// height goes to the other. With every section folded the panel is a
/// strip at the edge.
class const HomescreenSidePanel({
  required final double width,
  required final HomescreenSidePanelSelection selection,
  required final ActiveDeployWatch activeDeploy,
  required final DeployTrigger trigger,
  required final LocalRunRegistry? localRunRegistry,
  required final void Function(DeployJob job) onShowJob,
  required final VoidCallback onCloseJob,
  required final VoidCallback onOpenOngoingDeploy,
  required final void Function(LocalRunKey runKey) onRunSelected,
}) extends StatelessWidget {
  /// Most of the height a queue alone takes over an open run.
  static const _queueOverRunHeightShare = 0.45;

  @override
  Widget build(BuildContext context) {
    final List<_PanelSection> sections = [?_deploySection, ?_runSection];
    if (sections.every((section) => section.folded)) {
      return _FoldedPanelStrip(sections: sections);
    }
    final bool anotherSectionOpen =
        sections.where((section) => !section.folded).length > 1;
    return SizedBox(
      width: width,
      child: LayoutBuilder(
        builder: (context, constraints) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, section) in sections.indexed) ...[
              if (index > 0) const Divider(height: 1, color: EColors.border),
              if (section.folded)
                _FoldedSectionBar(section: section)
              else if (section.fitsContent && anotherSectionOpen)
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: math.max(
                      0,
                      constraints.maxHeight * _queueOverRunHeightShare,
                    ),
                  ),
                  child: section.content,
                )
              else if (section.fitsContent)
                Flexible(child: section.content)
              else
                Expanded(child: section.content),
            ],
          ],
        ),
      ),
    );
  }

  _PanelSection? get _deploySection {
    if (!selection.showsDeploy(
      hasQueuePanelContent: activeDeploy.hasQueuePanelContent,
    )) {
      return null;
    }
    final DeployJob? ongoing = activeDeploy.ongoing;
    final DeployJob? inlineJob = selection.inlineJob;
    return _PanelSection(
      title: inlineJob == null ? 'Queue' : 'Deploy',
      folded: selection.deployFolded,
      fitsContent: inlineJob == null,
      statusColor: ongoing == null
          ? EColors.textMuted
          : ongoing.status.statusTone.foreground,
      count: (ongoing == null ? 0 : 1) + activeDeploy.waiting.length,
      onUnfold: selection.unfoldDeploy,
      content: DeployQueuePanel(
        ongoing: activeDeploy.ongoing,
        waiting: activeDeploy.waiting,
        restartAfterQueue: activeDeploy.restartAfterQueue,
        ongoingRemaining: activeDeploy.ongoingRemainingEstimate,
        queueEstimate: activeDeploy.queueEstimate,
        waitingTypicalDurations: activeDeploy.waitingTypicalDurations,
        width: width,
        heightFitsContent: inlineJob == null,
        detail: inlineJob == null
            ? null
            : DeployJobDetail(
                key: ValueKey<String>(inlineJob.jobId),
                trigger: trigger,
                initialJob: inlineJob,
                inSideRail: true,
                onRetryStarted: onShowJob,
              ),
        onDismissDetail: onCloseJob,
        onFold: selection.foldDeploy,
        onOpenOngoing: onOpenOngoingDeploy,
        onCancelOngoing: activeDeploy.cancelOngoing,
        onCancelWaiting: (jobId) => activeDeploy.cancelWaiting(jobId),
        onReorderWaiting: activeDeploy.reorderWaiting,
      ),
    );
  }

  _PanelSection? get _runSection {
    final LocalRunControls? inlineRun = selection.inlineRun;
    if (inlineRun == null) return null;
    return _PanelSection(
      title: 'Run',
      folded: selection.runFolded,
      statusColor: inlineRun.state.status.chipTone.foreground,
      onUnfold: selection.unfoldRun,
      content: ESidePanel(
        title: 'Run',
        width: width,
        onDismiss: selection.closeRun,
        onFold: selection.foldRun,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LocalRunSwitcher(
              sessions: selection.runSwitcherSessions(localRunRegistry),
              selectedRunKey: inlineRun.state.runKey,
              onSessionSelected: onRunSelected,
            ),
            Expanded(
              child: LocalRunDetail(
                key: ObjectKey(inlineRun),
                session: inlineRun,
                inSideRail: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One of the side panel's sections: its open content, and what its folded
/// bar shows.
class const _PanelSection({
  required final String title,
  required final bool folded,
  required final Widget content,

  /// The open section sizes to its content rather than share the height.
  final bool fitsContent = false,
  required final Color statusColor,

  /// Deploys ongoing and waiting; zero shows none.
  final int count = 0,
  required final VoidCallback onUnfold,
});

/// A folded section: its title, status dot and count; a click unfolds it.
class const _FoldedSectionBar({required final _PanelSection section})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Unfold ${section.title}',
      child: ESurface(
        kind: ESurfaceKind.panel,
        borderRadius: BorderRadius.zero,
        onActivated: section.onUnfold,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            ELayout.spaceMd,
            ELayout.spaceSm,
            ELayout.spaceSm,
            ELayout.spaceSm,
          ),
          child: Row(
            children: [
              Text(section.title, style: EText.sectionTitle),
              ELayout.hSpace.sm,
              _SectionStatus(section: section),
              const Spacer(),
              const Icon(
                Icons.expand_more_rounded,
                size: 20,
                color: EColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Every section folded: the panel is a strip at the screen's edge, a
/// segment per section; a click unfolds that section.
class const _FoldedPanelStrip({required final List<_PanelSection> sections})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: HomescreenSidePanelSelection.foldedWidth,
      child: ESurface(
        kind: ESurfaceKind.panel,
        borderRadius: BorderRadius.zero,
        child: Column(
          children: [
            const SizedBox(height: ELayout.spaceMd),
            const Icon(
              Icons.chevron_left_rounded,
              size: 20,
              color: EColors.textMuted,
            ),
            for (final _PanelSection section in sections) _segment(section),
          ],
        ),
      ),
    );
  }

  Widget _segment(_PanelSection section) {
    return Tooltip(
      message: 'Unfold ${section.title}',
      child: InkWell(
        onTap: section.onUnfold,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: ELayout.spaceMd),
          child: Column(
            children: [
              _SectionStatus(section: section, vertical: true),
              ELayout.vSpace.md,
              RotatedBox(
                quarterTurns: 3,
                child: Text(section.title, style: EText.sectionTitle),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A folded section's status dot, then its count when it has one.
class const _SectionStatus({
  required final _PanelSection section,
  final bool vertical = false,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final List<Widget> parts = [
      Icon(Icons.circle, size: 8, color: section.statusColor),
      if (section.count > 0) ...[
        vertical ? ELayout.vSpace.xs : ELayout.hSpace.xs,
        Text(
          '${section.count}',
          style: EText.mono.copyWith(
            color: EColors.accentGlow,
            fontSize: ELayout.typeSize(12),
          ),
        ),
      ],
    ];
    if (vertical) return Column(children: parts);
    return Row(mainAxisSize: MainAxisSize.min, children: parts);
  }
}
