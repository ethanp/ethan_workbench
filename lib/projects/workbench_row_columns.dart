import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../deploy/deploy_platform.dart';
import 'project_list_entry.dart';
import 'workbench_column_headers.dart';
import 'workbench_repo_group.dart';
import 'workbench_row_backups_column.dart';
import 'workbench_row_cell.dart';
import 'workbench_row_deploy_column.dart';
import 'workbench_row_detail.dart';
import 'workbench_row_identity.dart';
import 'workbench_row_run_column.dart';
import 'workbench_row_source_column.dart';
import 'workbench_row_layout.dart';

/// What the project list shows: its columns and the entries whose names the
/// name column must fit. The homescreen selects one of its [layouts];
/// every row, repo group header, and the column headers read that one
/// [WorkbenchRowLayout], so cells line up down the list.
class const WorkbenchRowColumns({
  /// The screen's preferred platforms, not one project's.
  required final List<DeployPlatform> platforms,
  required final bool canRunLocally,
  required final List<ProjectListEntry> entries,
}) {
  /// Natural row layouts, in preference order. Full-detail compositions
  /// share one measurement. Measure fewer labels only after stacking.
  Iterable<WorkbenchRowLayout> layouts(TextScaler textScaler) sync* {
    final double identityWidth = _identityMinWidth(textScaler);
    final double cellHeight = WorkbenchRowCell.heightFor(textScaler);
    for (final details in WorkbenchRowDetails.narrowing) {
      final widths = _measureColumns(details, textScaler);
      WorkbenchRowLayout composed(WorkbenchRowComposition composition) =>
          WorkbenchRowLayout(
            composition: composition,
            details: details,
            identityWidth: identityWidth,
            cellHeight: cellHeight,
            groupIndent: entries.any((entry) => entry is RepoGroupEntry)
                ? WorkbenchRepoGroup.appIndent(cellHeight)
                : 0,
            columnWidths: widths,
          );
      if (details == WorkbenchRowDetails.all) {
        yield composed(WorkbenchRowComposition.table);
        yield composed(WorkbenchRowComposition.card);
      }
      final WorkbenchRowLayout tallCard = composed(
        WorkbenchRowComposition.tallCard,
      );
      yield tallCard;
      // A third line costs height, so only for the width it saves.
      final WorkbenchRowLayout stackedCard = composed(
        WorkbenchRowComposition.stackedCard,
      );
      if (stackedCard.contentWidth < tallCard.contentWidth) yield stackedCard;
    }
  }

  bool get _hasRunColumn => canRunLocally && platforms.isNotEmpty;

  /// The widest name line any entry needs: an app's icon, name and
  /// overdue backup, an app inside a repo group indented under it, or the group's own
  /// header.
  double _identityMinWidth(TextScaler textScaler) {
    double widest = WorkbenchColumnHeaders.projectLabelWidth(textScaler);
    for (final ProjectListEntry entry in entries) {
      final List<double> identityWidths = switch (entry) {
        SingleProjectEntry(:final project) => [
          WorkbenchRowIdentity.widthNeeded(project, textScaler: textScaler),
        ],
        final RepoGroupEntry repoGroup => [
          WorkbenchRepoGroupHeader.identityWidthNeeded(
            repoGroup,
            textScaler: textScaler,
          ),
          for (final project in repoGroup.projects)
            WorkbenchRepoGroup.appIndent(
                  WorkbenchRowCell.heightFor(textScaler),
                ) +
                WorkbenchRowIdentity.widthNeeded(
                  project,
                  textScaler: textScaler,
                ),
        ],
      };
      widest = identityWidths.fold(widest, math.max);
    }
    return widest.ceilToDouble();
  }

  Map<WorkbenchColumn, WorkbenchColumnWidths> _measureColumns(
    WorkbenchRowDetails details,
    TextScaler textScaler,
  ) {
    final Map<WorkbenchColumn, WorkbenchColumnWidths> measuredWidths = {
      for (final column in WorkbenchColumn.values)
        if (column != WorkbenchColumn.run || _hasRunColumn)
          column: switch (column) {
            WorkbenchColumn.source => WorkbenchRowSourceColumn.measure(
              details: details,
              textScaler: textScaler,
            ),
            WorkbenchColumn.deploy => WorkbenchRowDeployColumn.measure(
              platforms,
              details: details,
              textScaler: textScaler,
            ),
            WorkbenchColumn.backups => WorkbenchRowBackupsColumn.measure(
              textScaler: textScaler,
            ),
            WorkbenchColumn.run => WorkbenchRowRunColumn.measure(
              platforms,
              details: details,
              textScaler: textScaler,
            ),
          },
    };
    return {
      for (final MapEntry(key: column, value: widths) in measuredWidths.entries)
        column: WorkbenchColumnWidths(
          // A column of icons alone is still as wide as its narrowest
          // header label, so the label never runs into the next column.
          width: math.max(
            widths.width,
            WorkbenchColumnHeaders.labelWidth(
              column.narrowLabel,
              textScaler: textScaler,
            ),
          ),
          titleWidth: widths.titleWidth,
        ),
    };
  }
}
