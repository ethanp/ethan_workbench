import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../agents/unfinished_agents_note.dart';
import '../deploy/deploy_job.dart';
import '../deploy/deploy_platform.dart';
import '../run/flutter_run_device.dart';
import '../run/local_run_state.dart';
import 'project_app_icon_tile.dart';
import 'workbench_project.dart';
import 'workbench_repo_group.dart';
import 'workbench_row_deploy_column.dart';
import 'workbench_row_detail.dart';
import 'workbench_row_identity.dart';
import 'workbench_row_layout.dart';
import 'workbench_row_run_column.dart';
import 'workbench_row_source_column.dart';
import 'workbench_verb_columns.dart';

/// One project in the project list: its name line, then its SOURCE,
/// DEPLOY and RUN cells in the list's [WorkbenchRowLayout]. A project with no
/// platforms (a package) has no DEPLOY or RUN cells. The whole row is red
/// while the project's backup is overdue.
class const ProjectWorkbenchRow({
  super.key,
  required final WorkbenchProject project,

  /// The screen's target order. Omit unsupported targets within that order.
  required final List<DeployPlatform> platforms,
  required final LocalRunState Function(FlutterRunDevice device) runStateFor,

  /// Null when the list has no SOURCE column.
  required final WorkbenchRowSourceColumn source,
  final UnfinishedAgentsNote? unfinishedAgents,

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
  WorkbenchRowDeployColumn _deployColumn(List<DeployPlatform> supported) =>
      WorkbenchRowDeployColumn(
        project: project,
        platforms: supported,
        ongoingDeploy: ongoingDeploy,
        ongoingDeployRemaining: ongoingDeployRemaining,
        waitingDeploys: waitingDeploys,
        onDeploy: onDeploy,
        onOpenOngoingDeploy: onOpenOngoingDeploy,
      );

  WorkbenchRowRunColumn _runColumn(List<DeployPlatform> supported) =>
      WorkbenchRowRunColumn(
        platforms: supported,
        runStateFor: runStateFor,
        onRun: onRun,
        onStopRun: onStopRun,
      );

  @override
  Widget build(BuildContext context) {
    final WorkbenchVerbColumns? verbColumns = WorkbenchVerbColumns.maybeOf(
      context,
    );
    final Widget row = verbColumns == null
        ? _tableRow(context)
        : _verbRow(verbColumns, MediaQuery.textScalerOf(context));
    if (!project.isBackupOverdue) return row;
    return _redForOverdueBackup(row);
  }

  /// One cell per target of the chosen verb, blank where the project has
  /// none, so each target keeps its column down the list.
  Widget _verbRow(WorkbenchVerbColumns columns, TextScaler textScaler) {
    final WorkbenchRepoGroupGuide? guide = repoGroupGuide;
    final supported = platforms.where(project.supports).toList();
    final double indent = guide == null ? 0 : columns.groupIndent;
    final double identityWidth = WorkbenchRowIdentity.widthNeededStacked(
      project,
      unfinishedAgents: unfinishedAgents,
      iconEdge: columns.iconEdge,
      textScaler: textScaler,
    );
    final List<Widget?> cells = switch (columns.verb) {
      WorkbenchVerb.deploy => [
        for (final platform in platforms)
          supported.contains(platform)
              ? _deployColumn(supported).cellFor(
                  platform,
                  details: WorkbenchRowDetails.underTargetHeaders,
                )
              : null,
      ],
      WorkbenchVerb.run => [
        for (final (platform, device) in platforms.runTargets)
          supported.contains(platform)
              ? _runColumn(supported).cellFor(
                  device,
                  platform: platform,
                  details: WorkbenchRowDetails.underTargetHeaders,
                )
              : null,
      ],
      WorkbenchVerb.source => [
        source.changesCell(showsTitle: false),
        source.lineAgeCell(showsTitle: false),
      ],
    };
    final Widget row = columns.row(
      icon: ProjectAppIconTile(
        iconPngBytes: project.iconPngBytes,
        size: columns.iconEdge,
      ),
      indent: indent,
      identity: WorkbenchRowIdentity(
        project: project,
        backupUnderName: true,
        unfinishedAgents: unfinishedAgents,
      ),
      identityWidth: identityWidth,
      cells: cells,
    );
    if (guide == null) return row;
    return WorkbenchRepoGroupGuideLine(
      guide: guide,
      iconEdge: columns.iconEdge,
      appIconCenterY: columns.appIconCenterY(
        besideName: columns.fitsBesideName(
          identityWidth: identityWidth,
          cells: cells,
          indent: indent,
        ),
      ),
      row: row,
    );
  }

  Widget _tableRow(BuildContext context) {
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
      identity: WorkbenchRowIdentity(
        project: project,
        unfinishedAgents: unfinishedAgents,
      ),
      cells: {
        if (supported.isNotEmpty) ...{
          WorkbenchColumn.deploy: _deployColumn(supported).cells(layout),
          if (layout.columnWidths.containsKey(WorkbenchColumn.run))
            WorkbenchColumn.run: _runColumn(supported).cells(layout),
        },
        WorkbenchColumn.source: source.cells(layout),
      },
    );
    if (guide == null) return row;
    return WorkbenchRepoGroupGuideLine(
      guide: guide,
      iconEdge: layout.cellHeight,
      row: row,
    );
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
