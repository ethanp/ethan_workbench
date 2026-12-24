import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../deploy/deploy_job.dart';
import '../deploy/deploy_platform.dart';
import '../run/flutter_run_device.dart';
import '../run/local_run_state.dart';
import 'project_app_icon_tile.dart';
import 'workbench_project.dart';
import 'workbench_repo_group.dart';
import 'workbench_row_deploy_column.dart';
import 'workbench_row_identity.dart';
import 'workbench_row_layout.dart';
import 'workbench_row_run_column.dart';
import 'workbench_row_source_column.dart';

/// One project in the project list: its name line, then its DEPLOY, RUN
/// and SOURCE cells in the list's [WorkbenchRowLayout]. A project with no
/// platforms (a package) has no DEPLOY or RUN cells. The whole row is red
/// while the project's backup is overdue.
class const ProjectWorkbenchRow({
  super.key,
  required final WorkbenchProject project,

  /// The screen's target order. Omit unsupported targets within that order.
  required final List<DeployPlatform> platforms,
  required final LocalRunState Function(FlutterRunDevice device) runStateFor,

  /// Null when the list has no SOURCE column.
  required final WorkbenchRowSourceColumn? source,

  /// The row's stretch of its repo group's guide; null outside a group.
  /// Inside one, the name line sits indented under the group's header.
  final WorkbenchRepoGroupGuide? repoGroupGuide,
  final DeployJob? ongoingDeploy,

  /// Time left on [ongoingDeploy] as of now; null without an estimate.
  required final Duration? Function() ongoingDeployRemaining,
  final List<DeployJob> waitingDeploys = const [],
  required final ValueChanged<DeployPlatform> onDeploy,
  required final ValueChanged<FlutterRunDevice> onRun,
  required final ValueChanged<FlutterRunDevice> onStopRun,
  required final VoidCallback onOpenOngoingDeploy,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final WorkbenchRowLayout layout = WorkbenchRowLayout.of(context);
    final WorkbenchRepoGroupGuide? guide = repoGroupGuide;
    final supported = platforms.where(project.supports).toList();
    final Widget row = layout.arrange(
      icon: ProjectAppIconTile(
        iconPngBytes: project.iconPngBytes,
        size: layout.appIconSize,
      ),
      iconEdge: layout.appIconSize,
      indent: guide == null ? 0 : layout.groupIndent,
      identity: WorkbenchRowIdentity(project: project),
      cells: {
        if (supported.isNotEmpty) ...{
          WorkbenchColumn.deploy: WorkbenchRowDeployColumn(
            project: project,
            platforms: supported,
            ongoingDeploy: ongoingDeploy,
            ongoingDeployRemaining: ongoingDeployRemaining,
            waitingDeploys: waitingDeploys,
            onDeploy: onDeploy,
            onOpenOngoingDeploy: onOpenOngoingDeploy,
          ).cells(layout),
          if (layout.columnWidths.containsKey(WorkbenchColumn.run))
            WorkbenchColumn.run: WorkbenchRowRunColumn(
              platforms: supported,
              runStateFor: runStateFor,
              onRun: onRun,
              onStopRun: onStopRun,
            ).cells(layout),
        },
        if (source != null) WorkbenchColumn.source: source!.cells(layout),
      },
    );
    final Widget rowOnGuide = guide == null
        ? row
        : WorkbenchRepoGroupGuideLine(guide: guide, row: row);
    if (!project.isBackupOverdue) return rowOnGuide;
    return _redForOverdueBackup(rowOnGuide);
  }

  /// Rounded like the inside of the list's panel, so the last row's red
  /// stays within the panel's corners.
  Widget _redForOverdueBackup(Widget row) => DecoratedBox(
    decoration: BoxDecoration(
      color: EColors.dangerSoft,
      borderRadius: BorderRadius.circular(
        WorkbenchRowLayout.panelRadius - WorkbenchRowLayout.panelBorderWidth,
      ),
    ),
    child: row,
  );
}
