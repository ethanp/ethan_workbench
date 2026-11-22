import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../commit/uncommitted_change_counts.dart';
import '../deploy/deploy_job.dart';
import '../deploy/deploy_platform.dart';
import '../run/flutter_run_device.dart';
import '../run/local_run_state.dart';
import '../ui/widgets/e_action_cluster.dart';
import 'workbench_project.dart';
import 'workbench_row_deploy_column.dart';
import 'workbench_row_identity.dart';
import 'workbench_row_layout.dart';
import 'workbench_row_run_column.dart';
import 'workbench_row_source_column.dart';

/// One project in the workbench list: identity, then RUN / DEPLOY / SOURCE
/// wells under the list's column headers.
class const ProjectWorkbenchRow({
  super.key,
  required final WorkbenchProject project,
  required final WorkbenchRowColumns columns,

  /// This project's platforms; empty leaves RUN and DEPLOY blank.
  required final List<DeployPlatform> platforms,
  required final LocalRunState Function(FlutterRunDevice device) runStateFor,
  final String lineAgeSubtitle = '…',
  final bool showCommit = false,
  final UncommittedChangeCounts? uncommittedChanges,
  final DeployJob? ongoingDeploy,
  final List<DeployJob> waitingDeploys = const [],
  required final VoidCallback onLineAge,
  final VoidCallback? onCommit,
  required final ValueChanged<DeployPlatform> onDeploy,
  required final ValueChanged<FlutterRunDevice> onRun,
  required final ValueChanged<FlutterRunDevice> onStopRun,
  required final VoidCallback onOpenOngoingDeploy,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final compact = EWidthClass.of(context).isCompact;
    final rowPadH = compact
        ? WorkbenchRowLayout.compactRowPadH
        : WorkbenchRowLayout.rowPadH;
    return ESurface(
      kind: ESurfaceKind.row,
      attention:
          project.hasChangedSources ||
          FlutterRunDevice.all.any(
            (device) => runStateFor(device).status.isActive,
          ) ||
          ongoingDeploy != null,
      padding: EdgeInsets.fromLTRB(
        rowPadH,
        WorkbenchRowLayout.rowPadV,
        rowPadH,
        WorkbenchRowLayout.rowPadV,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) => _identityBesideColumns(
          columns.widthsFor(constraints.maxWidth, compact: compact),
          columnGap: compact
              ? WorkbenchRowLayout.compactColumnGap
              : WorkbenchRowLayout.columnGap,
        ),
      ),
    );
  }

  Widget _identityBesideColumns(
    WorkbenchRowSlotWidths widths, {
    required double columnGap,
  }) {
    final List<Widget> wells = _columnWells(widths, columnGap: columnGap);
    return Row(
      children: [
        if (widths.identity > 0) ...[
          SizedBox(
            width: widths.identity,
            child: WorkbenchRowIdentity(project: project),
          ),
          if (wells.isNotEmpty) const SizedBox(width: ELayout.spaceMd),
        ],
        ...wells,
      ],
    );
  }

  List<Widget> _columnWells(
    WorkbenchRowSlotWidths widths, {
    required double columnGap,
  }) {
    final wells = <Widget>[];
    void addWell(double width, Widget well) {
      if (width <= 0) return;
      if (wells.isNotEmpty) wells.add(SizedBox(width: columnGap));
      wells.add(SizedBox(width: width, child: well));
    }

    addWell(
      widths.run,
      platforms.isEmpty
          ? const SizedBox(height: EActionCluster.wellHeight)
          : WorkbenchRowRunColumn(
              project: project,
              platforms: platforms,
              runStateFor: runStateFor,
              onRun: onRun,
              onStopRun: onStopRun,
            ),
    );
    addWell(
      widths.deploy,
      platforms.isEmpty
          ? const SizedBox(height: EActionCluster.wellHeight)
          : WorkbenchRowDeployColumn(
              project: project,
              platforms: platforms,
              ongoingDeploy: ongoingDeploy,
              waitingDeploys: waitingDeploys,
              onDeploy: onDeploy,
              onOpenOngoingDeploy: onOpenOngoingDeploy,
            ),
    );
    addWell(
      widths.source,
      WorkbenchRowSourceColumn(
        showLineAge: columns.showSource,
        lineAgeSubtitle: lineAgeSubtitle,
        onLineAge: onLineAge,
        showCommit: showCommit,
        uncommittedChanges: uncommittedChanges,
        onCommit: onCommit,
      ),
    );
    return wells;
  }
}
