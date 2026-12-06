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
import '../run/local_run_state.dart';
import '../run/local_run_switcher.dart';
import 'active_deploy_watch.dart';
import 'workbench_row_layout.dart';

class const HomescreenPaneWidths({
  required final double deploy,
  required final double run,
});

/// Inline deploy/run rail selection and pane width math for the homescreen.
class HomescreenRailSelection({required final void Function() onChanged}) {
  static const queueOnlyWidth = 260.0;
  static const detailPaneMinWidth = 440.0;
  static const listMinWidth = 240.0;
  static const collapsedRailWidth = 44.0;

  DeployJob? inlineJob;
  LocalRunControls? inlineRun;
  var runRailClosedByUser = false;

  /// A rail shrunk to a slim edge strip; its deploy queue or run keeps going.
  var runRailCollapsed = false;
  var deployRailCollapsed = false;

  bool showSideRail({
    required bool compact,
    required bool hasQueuePanelContent,
  }) {
    return !compact &&
        (hasQueuePanelContent || inlineJob != null || inlineRun != null);
  }

  double deployPaneMinWidth({required bool hasQueuePanelContent}) {
    if (!hasQueuePanelContent && inlineJob == null) return 0;
    if (deployRailCollapsed) return collapsedRailWidth;
    return inlineJob != null ? detailPaneMinWidth : queueOnlyWidth;
  }

  double get runPaneMinWidth {
    if (inlineRun == null) return 0;
    return runRailCollapsed ? collapsedRailWidth : detailPaneMinWidth;
  }

  HomescreenPaneWidths paneWidths({
    required double totalWidth,
    required bool compact,
    required WorkbenchRowColumns rowColumns,
    required double textScale,
    required bool hasQueuePanelContent,
  }) {
    final deployMin = deployPaneMinWidth(
      hasQueuePanelContent: hasQueuePanelContent,
    );
    final runMin = runPaneMinWidth;
    final paneBudget = math.max(0.0, totalWidth - listMinWidth);
    if (deployMin + runMin > paneBudget) {
      final shrink = paneBudget / (deployMin + runMin);
      return HomescreenPaneWidths(
        deploy: deployMin * shrink,
        run: runMin * shrink,
      );
    }
    final listPadH = compact ? 6.0 : ELayout.spaceXl;
    final saturatedListWidth =
        listPadH * 2 +
        rowColumns.saturatedRowWidth(compact: compact, textScale: textScale);
    final surplus = math.max(
      0.0,
      totalWidth - saturatedListWidth - deployMin - runMin,
    );
    // Collapsed rails stay at their strip width; the others share the surplus.
    final bool deployGrows = deployMin > 0 && !deployRailCollapsed;
    final bool runGrows = runMin > 0 && !runRailCollapsed;
    final int growingRails = (deployGrows ? 1 : 0) + (runGrows ? 1 : 0);
    final double share = growingRails == 0 ? 0 : surplus / growingRails;
    return HomescreenPaneWidths(
      deploy: deployMin + (deployGrows ? share : 0),
      run: runMin + (runGrows ? share : 0),
    );
  }

  void keepBuildLogOnNowJob(DeployJob? ongoing) {
    if (inlineJob == null) return;
    if (ongoing == null) return;
    if (ongoing.jobId == inlineJob!.jobId) return;
    inlineJob = ongoing;
  }

  void showJobInSideRail(DeployJob job) {
    deployRailCollapsed = false;
    inlineJob = job;
    onChanged();
  }

  void closeInlineJob() {
    inlineJob = null;
    onChanged();
  }

  void showRunInSideRail(
    LocalRunControls controls, {
    required DeployJob? ongoingDeploy,
  }) {
    runRailClosedByUser = false;
    runRailCollapsed = false;
    inlineRun = controls;
    _closeFinishedDeployPane(ongoingDeploy);
    onChanged();
  }

  void _closeFinishedDeployPane(DeployJob? ongoingDeploy) {
    final job = inlineJob;
    if (job == null) return;
    if (_inlineJobIsActiveRunner(job, ongoingDeploy)) return;
    inlineJob = null;
  }

  bool _inlineJobIsActiveRunner(DeployJob job, DeployJob? ongoingDeploy) {
    if (ongoingDeploy == null) return false;
    if (ongoingDeploy.jobId != job.jobId) return false;
    return ongoingDeploy.status.isActiveRunner;
  }

  void closeInlineRun() {
    runRailClosedByUser = true;
    runRailCollapsed = false;
    inlineRun = null;
    onChanged();
  }

  void collapseRunRail() {
    runRailCollapsed = true;
    onChanged();
  }

  void collapseDeployRail() {
    deployRailCollapsed = true;
    onChanged();
  }

  void expandDeployRail() {
    deployRailCollapsed = false;
    onChanged();
  }

  void expandRunRail() {
    runRailCollapsed = false;
    onChanged();
  }

  void adoptRestoredActiveRunInRail(LocalRunRegistry? registry) {
    if (inlineRun != null || runRailClosedByUser) return;
    if (registry == null) return;
    for (final runState in registry.knownStates) {
      if (!runState.status.isActive) continue;
      final runKey = runState.runKey;
      if (runKey == null) continue;
      inlineRun = registry.controlsFor(runKey);
      return;
    }
  }

  List<LocalRunState> runPaneSessions(LocalRunRegistry? registry) {
    final active = [
      if (registry != null)
        for (final runState in registry.knownStates)
          if (runState.status.isActive) runState,
    ];
    final selected = inlineRun?.state;
    if (selected != null) {
      final selectedKey = selected.runKey;
      if (selectedKey != null &&
          !active.any((runState) => runState.runKey == selectedKey)) {
        return [selected, ...active];
      }
    }
    return active;
  }
}

class const HomescreenSideRails({
  required final Widget list,
  required final HomescreenPaneWidths paneWidths,
  required final Widget? deployPane,
  required final Widget? runPane,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: list),
        if (paneWidths.deploy > 0) deployPane!,
        if (paneWidths.run > 0) runPane!,
      ],
    );
  }
}

class const HomescreenDeployPane({
  required final double width,
  required final ActiveDeployWatch activeDeploy,
  required final DeployTrigger trigger,
  required final DeployJob? inlineJob,
  required final void Function(DeployJob job) onShowJob,
  required final VoidCallback onDismiss,
  required final VoidCallback onOpenOngoing,
  required final VoidCallback onCollapse,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return DeployQueuePanel(
      ongoing: activeDeploy.ongoing,
      waiting: activeDeploy.waiting,
      restartAfterQueue: activeDeploy.restartAfterQueue,
      ongoingRemaining: activeDeploy.ongoingRemainingEstimate,
      queueEstimate: activeDeploy.queueEstimate,
      waitingTypicalDurations: activeDeploy.waitingTypicalDurations,
      width: width,
      detail: inlineJob == null
          ? null
          : DeployJobDetail(
              key: ValueKey<String>(inlineJob!.jobId),
              trigger: trigger,
              initialJob: inlineJob!,
              inSideRail: true,
              onRetryStarted: onShowJob,
            ),
      onDismissDetail: onDismiss,
      onCollapse: onCollapse,
      onOpenOngoing: onOpenOngoing,
      onCancelOngoing: activeDeploy.cancelOngoing,
      onCancelWaiting: (jobId) => activeDeploy.cancelWaiting(jobId),
      onReorderWaiting: activeDeploy.reorderWaiting,
    );
  }
}

class const HomescreenRunPane({
  required final double width,
  required final LocalRunControls inlineRun,
  required final List<LocalRunState> sessions,
  required final void Function(LocalRunKey runKey) onSessionSelected,
  required final VoidCallback onDismiss,
  required final VoidCallback onCollapse,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return ESidePanel(
      title: 'Run',
      width: width,
      onDismiss: onDismiss,
      onCollapse: onCollapse,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LocalRunSwitcher(
            sessions: sessions,
            selectedRunKey: inlineRun.state.runKey,
            onSessionSelected: onSessionSelected,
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
    );
  }
}

/// A rail collapsed to an edge strip: tap anywhere on it to expand. The dot
/// colors the rail's state, and [count] (when given) numbers what it holds.
class const HomescreenCollapsedRail({
  required final String title,
  required final Color statusColor,
  required final VoidCallback onExpand,
  final int count = 0,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: HomescreenRailSelection.collapsedRailWidth,
      child: ESurface(
        kind: ESurfaceKind.panel,
        borderRadius: BorderRadius.zero,
        onActivated: onExpand,
        child: Tooltip(
          message: 'Expand $title',
          child: Column(
            children: [
              const SizedBox(height: ELayout.spaceMd),
              const Icon(
                Icons.chevron_left_rounded,
                size: 20,
                color: EColors.textMuted,
              ),
              const SizedBox(height: ELayout.spaceMd),
              Icon(Icons.circle, size: 8, color: statusColor),
              if (count > 0) ...[
                const SizedBox(height: ELayout.spaceSm),
                Text(
                  '$count',
                  style: EText.mono.copyWith(
                    color: EColors.accentGlow,
                    fontSize: ELayout.typeSize(12),
                  ),
                ),
              ],
              const SizedBox(height: ELayout.spaceMd),
              RotatedBox(
                quarterTurns: 3,
                child: Text(title, style: EText.sectionTitle),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
