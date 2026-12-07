import 'package:material_ui/material_ui.dart';

import '../deploy/deploy_job.dart';
import '../deploy/deploy_queue_panel.dart';
import '../run/local_run_controls.dart';
import '../run/local_run_registry.dart';
import '../run/local_run_state.dart';

/// What the homescreen's side panel holds, and which of its sections are
/// folded: the deploy queue (a job's log under it) above the run being
/// watched.
class HomescreenSidePanelSelection({required final void Function() onChanged}) {
  /// A deploy checklist and its log need more space than compact run controls.
  static const jobWidths = BoxConstraints(minWidth: 440);
  static const runWidths = BoxConstraints(
    minWidth: DeployQueuePanel.queueOnlyWidth,
  );

  /// The panel with every section folded: a strip at the screen's edge.
  static const foldedWidth = 44.0;

  DeployJob? inlineJob;
  LocalRunControls? inlineRun;
  var runClosedByUser = false;

  /// A folded section shrinks to its title bar; its deploy queue or run
  /// keeps going.
  var deployFolded = false;
  var runFolded = false;

  bool get detailOpen =>
      (inlineJob != null && !deployFolded) || (inlineRun != null && !runFolded);

  bool showsDeploy({required bool hasQueuePanelContent}) =>
      hasQueuePanelContent || inlineJob != null;

  /// The widths the panel can take with what it holds: none when it holds
  /// nothing, the strip when every section is folded, otherwise at least
  /// what its open sections read well at, and any width past that.
  BoxConstraints widths({required bool hasQueuePanelContent}) {
    final bool deployShown = showsDeploy(
      hasQueuePanelContent: hasQueuePanelContent,
    );
    final bool runShown = inlineRun != null;
    if (!deployShown && !runShown) return BoxConstraints.tight(Size.zero);
    final bool deployOpen = deployShown && !deployFolded;
    final bool runOpen = runShown && !runFolded;
    if (!deployOpen && !runOpen) {
      return const BoxConstraints.tightFor(width: foldedWidth);
    }
    if (deployOpen && inlineJob != null) return jobWidths;
    if (runOpen) return runWidths;
    return const BoxConstraints.tightFor(
      width: DeployQueuePanel.queueOnlyWidth,
    );
  }

  /// Follows the deploy queue: a job's log on show moves on to the job that
  /// is now ongoing.
  void keepJobLogOnOngoingJob(DeployJob? ongoing) {
    if (inlineJob == null) return;
    if (ongoing == null) return;
    if (ongoing.jobId == inlineJob!.jobId) return;
    inlineJob = ongoing;
  }

  void showJob(DeployJob job) {
    deployFolded = false;
    inlineJob = job;
    onChanged();
  }

  void closeJob() {
    inlineJob = null;
    onChanged();
  }

  /// Shows [controls]' run, closing the log of a deploy that has finished:
  /// the run is what is being watched now.
  void showRun(LocalRunControls controls, {required DeployJob? ongoingDeploy}) {
    runClosedByUser = false;
    runFolded = false;
    inlineRun = controls;
    final DeployJob? job = inlineJob;
    if (job != null && !_isActiveRunner(job, ongoingDeploy)) inlineJob = null;
    onChanged();
  }

  bool _isActiveRunner(DeployJob job, DeployJob? ongoingDeploy) {
    if (ongoingDeploy == null) return false;
    if (ongoingDeploy.jobId != job.jobId) return false;
    return ongoingDeploy.status.isActiveRunner;
  }

  void closeRun() {
    runClosedByUser = true;
    runFolded = false;
    inlineRun = null;
    onChanged();
  }

  void foldDeploy() {
    deployFolded = true;
    onChanged();
  }

  void unfoldDeploy() {
    deployFolded = false;
    onChanged();
  }

  void foldRun() {
    runFolded = true;
    onChanged();
  }

  void unfoldRun() {
    runFolded = false;
    onChanged();
  }

  /// Shows a run the registry restored as active, unless the user closed
  /// the run section or it already shows one.
  void adoptRestoredActiveRun(LocalRunRegistry? registry) {
    if (inlineRun != null || runClosedByUser) return;
    if (registry == null) return;
    for (final LocalRunState runState in registry.knownStates) {
      if (!runState.status.isActive) continue;
      final runKey = runState.runKey;
      if (runKey == null) continue;
      inlineRun = registry.controlsFor(runKey);
      return;
    }
  }

  /// The runs to switch between: every active one, and the shown run even
  /// once it has ended.
  List<LocalRunState> runSwitcherSessions(LocalRunRegistry? registry) {
    final List<LocalRunState> activeRuns = [
      if (registry != null)
        for (final runState in registry.knownStates)
          if (runState.status.isActive) runState,
    ];
    final LocalRunState? shown = inlineRun?.state;
    final shownKey = shown?.runKey;
    if (shown == null || shownKey == null) return activeRuns;
    if (activeRuns.any((runState) => runState.runKey == shownKey)) {
      return activeRuns;
    }
    return [shown, ...activeRuns];
  }
}
