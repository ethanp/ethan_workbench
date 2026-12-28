import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../run/local_run_controls.dart';
import '../run/local_run_key.dart';
import '../run/local_run_registry.dart';
import '../run/local_run_screen.dart';
import '../run/local_run_switcher.dart';
import '../ui/workbench_domain_appearance.dart';
import 'run_side_panel_selection.dart';

/// The debug run being watched, beside the project list. Folded, it is a
/// strip at the screen's edge.
class const RunSidePanel({
  super.key,
  required final double width,
  required final LocalRunControls shownRun,
  required final RunSidePanelSelection selection,
  required final LocalRunRegistry? localRunRegistry,
  required final void Function(LocalRunKey runKey) onRunSelected,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    if (selection.folded) return _foldedStrip();
    return ESidePanel(
      title: 'Run',
      width: width,
      onDismiss: selection.close,
      onFold: selection.fold,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LocalRunSwitcher(
            sessions: selection.runSwitcherSessions(localRunRegistry),
            selectedRunKey: shownRun.state.runKey,
            onSessionSelected: onRunSelected,
          ),
          Expanded(
            child: LocalRunDetail(
              key: ObjectKey(shownRun),
              session: shownRun,
              inSideRail: true,
            ),
          ),
        ],
      ),
    );
  }

  Widget _foldedStrip() {
    return SizedBox(
      width: RunSidePanelSelection.foldedWidth,
      child: Tooltip(
        message: 'Unfold Run',
        child: ESurface(
          kind: ESurfaceKind.panel,
          borderRadius: BorderRadius.zero,
          onActivated: selection.unfold,
          child: Column(
            children: [
              ELayout.vSpace.md,
              const Icon(
                Icons.chevron_left_rounded,
                size: 20,
                color: EColors.textMuted,
              ),
              ELayout.vSpace.md,
              Icon(
                Icons.circle,
                size: 8,
                color: shownRun.state.status.chipTone.foreground,
              ),
              ELayout.vSpace.md,
              RotatedBox(
                quarterTurns: 3,
                child: Text('Run', style: EText.sectionTitle),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
