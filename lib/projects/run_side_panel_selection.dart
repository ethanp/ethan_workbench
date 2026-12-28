import 'package:material_ui/material_ui.dart';

import '../run/local_run_controls.dart';
import '../run/local_run_registry.dart';
import '../run/local_run_state.dart';

/// Which debug run the side panel shows, and whether it is folded.
class RunSidePanelSelection({required final void Function() onChanged}) {
  static const runWidths = BoxConstraints(minWidth: 260);

  /// The folded panel: a strip at the screen's edge.
  static const foldedWidth = 44.0;

  LocalRunControls? shownRun;
  var _closedByUser = false;

  /// A folded panel's run keeps going.
  var folded = false;

  bool get detailOpen => shownRun != null && !folded;

  /// The widths the panel can take: none without a run, the strip when
  /// folded, otherwise at least what a run reads well at.
  BoxConstraints get widths {
    if (shownRun == null) return BoxConstraints.tight(Size.zero);
    if (folded) return const BoxConstraints.tightFor(width: foldedWidth);
    return runWidths;
  }

  void showRun(LocalRunControls controls) {
    _closedByUser = false;
    folded = false;
    shownRun = controls;
    onChanged();
  }

  void close() {
    _closedByUser = true;
    folded = false;
    shownRun = null;
    onChanged();
  }

  void fold() {
    folded = true;
    onChanged();
  }

  void unfold() {
    folded = false;
    onChanged();
  }

  /// Shows a run the registry restored as active, unless the user closed
  /// the panel or it already shows one.
  void adoptRestoredActiveRun(LocalRunRegistry? registry) {
    if (shownRun != null || _closedByUser) return;
    if (registry == null) return;
    for (final LocalRunState runState in registry.knownStates) {
      if (!runState.status.isActive) continue;
      final runKey = runState.runKey;
      if (runKey == null) continue;
      shownRun = registry.controlsFor(runKey);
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
    final LocalRunState? shown = shownRun?.state;
    final shownKey = shown?.runKey;
    if (shown == null || shownKey == null) return activeRuns;
    if (activeRuns.any((runState) => runState.runKey == shownKey)) {
      return activeRuns;
    }
    return [shown, ...activeRuns];
  }
}
