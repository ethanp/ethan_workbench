import 'dart:math' as math;

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../deploy/deploy_platform.dart';
import '../run/flutter_run_device.dart';
import 'workbench_column_headers.dart';
import 'workbench_repo_group.dart';
import 'workbench_row_backups_column.dart';
import 'workbench_row_cell.dart';
import 'workbench_row_deploy_column.dart';
import 'workbench_row_detail.dart';
import 'workbench_row_identity.dart';
import 'workbench_row_layout.dart';
import 'workbench_row_run_column.dart';
import 'workbench_row_source_column.dart';

/// What a compact project list is for right now. It shows one at a time,
/// switched in the order of the table's [WorkbenchColumn]s.
enum WorkbenchVerb({required final IconData icon}) {
  source(icon: Icons.commit_rounded),
  deploy(icon: Icons.rocket_launch_rounded),
  backups(icon: Icons.storage_rounded),
  run(icon: Icons.play_arrow_rounded);

  String get label => nameAsCapitalizedWords;
}

/// The compact project list's geometry: a column per target of [verb] at the
/// trailing edge. An entry's name sits beside its cells, or above them when
/// the two do not fit on one line; either way the cells stay in their
/// columns. The column headers, repo group headers and app rows all read
/// this from their [WorkbenchVerbColumnsScope].
class const WorkbenchVerbColumns._({
  required final WorkbenchVerb verb,
  required final List<String> labels,

  /// One per label, shrunk in proportion when they cannot all fit beside
  /// the leading icon.
  required final List<double> columnWidths,

  /// The app icon and repo folder, square.
  required final double iconEdge,

  /// A row inside its side padding.
  required final double rowWidth,
}) {
  factory of({
    required WorkbenchVerb verb,
    required List<DeployPlatform> platforms,
    required double rowWidth,
    required TextScaler textScaler,
  }) {
    const details = WorkbenchRowDetails.underTargetHeaders;
    final List<(String, double)> labelledCells = switch (verb) {
      WorkbenchVerb.deploy => [
        for (final platform in platforms)
          (
            platform.deployTargetLabel,
            WorkbenchRowDeployColumn.measure(
              platforms,
              details: details,
              textScaler: textScaler,
            ).width,
          ),
      ],
      WorkbenchVerb.backups => [
        ('Last', WorkbenchRowBackupsColumn.lastCellWidth(textScaler)),
        ('Size', WorkbenchRowBackupsColumn.sizeCellWidth(textScaler)),
      ],
      WorkbenchVerb.run => [
        for (final (_, device) in platforms.runTargets)
          (
            device == FlutterRunDevice.meSim ? 'Sim' : device.runColumnName,
            WorkbenchRowRunColumn.measure(
              platforms,
              details: details,
              textScaler: textScaler,
            ).width,
          ),
      ],
      WorkbenchVerb.source => [
        (
          'Changes',
          WorkbenchRowSourceColumn.changesCellWidth(
            details: details,
            textScaler: textScaler,
          ),
        ),
        (
          'Line age',
          WorkbenchRowSourceColumn.lineAgeCellWidth(
            details: details,
            textScaler: textScaler,
          ),
        ),
      ],
    };
    final List<String> labels = [
      for (final (label, _) in labelledCells) label.toUpperCase(),
    ];
    final List<double> natural = [
      for (final (index, (_, cellWidth)) in labelledCells.indexed)
        math.max(
          cellWidth,
          WorkbenchColumnHeaders.labelWidth(
            labels[index],
            textScaler: textScaler,
          ),
        ),
    ];
    final double iconEdge = WorkbenchRowCell.heightFor(textScaler);
    // Cells on their own line start right of the icon, clear of a repo
    // group's guide.
    final double room =
        rowWidth -
        WorkbenchRepoGroup.appIndent(iconEdge) -
        iconEdge -
        WorkbenchRowIdentity.iconGap;
    final EAlignedColumns<int> columns = EAlignedColumns(
      widths: {for (final (index, width) in natural.indexed) index: width},
      gap: _columnGap,
    ).fittedTo(room);
    return WorkbenchVerbColumns._(
      verb: verb,
      labels: labels,
      columnWidths: columns.widths.values.toList(),
      iconEdge: iconEdge,
      rowWidth: rowWidth,
    );
  }

  static double get _columnGap => ELayout.typeSize(5);

  EAlignedColumns<int> get _alignedColumns => EAlignedColumns(
    widths: {for (final (index, width) in columnWidths.indexed) index: width},
    gap: _columnGap,
  );

  double get groupIndent => WorkbenchRepoGroup.appIndent(iconEdge);

  /// Whether a name needing [identityWidth] (icon included) fits on the line
  /// with [cells]. Blank leading columns are room the name may use.
  bool fitsBesideName({
    required double identityWidth,
    required List<Widget?> cells,
    double indent = 0,
  }) {
    final int first = cells.indexWhere((cell) => cell != null);
    if (first < 0) return true;
    final List<int> used = [
      for (var index = first; index < columnWidths.length; index++) index,
    ];
    final double taken = _columnGap + _alignedColumns.lineWidth(used);
    return indent + identityWidth + taken <= rowWidth;
  }

  /// Where the icon sits on a row whose cells are on their own line; null
  /// when it is centered on the row.
  double? appIconCenterY({required bool besideName}) =>
      besideName ? null : WorkbenchRowLayout.rowPadV + iconEdge / 2;

  static WorkbenchVerbColumns? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<WorkbenchVerbColumnsScope>()
      ?.columns;

  /// One entry of the list: [icon] in the leading gutter, pushed in by
  /// [indent], then the name and a cell per column; null leaves one blank.
  /// No [cells] at all gives the name the whole row.
  Widget row({
    required Widget icon,
    required Widget identity,
    required double identityWidth,
    required List<Widget?> cells,
    double indent = 0,
  }) {
    final bool besideName = fitsBesideName(
      identityWidth: identityWidth,
      cells: cells,
      indent: indent,
    );
    final int first = cells.indexWhere((cell) => cell != null);
    final Widget nameLine = Row(
      children: [
        SizedBox.square(dimension: iconEdge, child: icon),
        SizedBox(width: WorkbenchRowIdentity.iconGap),
        Expanded(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: iconEdge),
            child: Align(alignment: Alignment.centerLeft, child: identity),
          ),
        ),
      ],
    );
    final List<int> visibleColumns = [
      if (first >= 0)
        for (var index = besideName ? first : 0; index < cells.length; index++)
          index,
    ];
    final List<Widget> slots = [
      if (visibleColumns.isNotEmpty) SizedBox(width: _columnGap),
      ..._alignedColumns.line(visibleColumns, {
        for (final index in visibleColumns) index: cells[index],
      }, height: iconEdge),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(
        WorkbenchRowLayout.rowPadH + indent,
        WorkbenchRowLayout.rowPadV,
        WorkbenchRowLayout.rowPadH,
        WorkbenchRowLayout.rowPadV,
      ),
      child: besideName
          ? Row(
              children: [
                Expanded(child: nameLine),
                ...slots,
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                nameLine,
                SizedBox(height: WorkbenchRowLayout.lineGap),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: slots),
              ],
            ),
    );
  }

  /// The column headers, over their columns.
  Widget headers() => Padding(
    padding: EdgeInsets.symmetric(
      horizontal: WorkbenchRowLayout.rowPadH,
      vertical: ELayout.typeSize(8),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        if (labels.isNotEmpty) SizedBox(width: _columnGap),
        ..._alignedColumns.line(
          [for (final (index, _) in labels.indexed) index],
          {
            for (final (index, label) in labels.indexed)
              index: Padding(
                padding: EdgeInsets.only(left: WorkbenchRowCell.contentInset),
                child: Text(
                  label,
                  style: WorkbenchColumnHeaders.labelStyle,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.clip,
                ),
              ),
          },
        ),
      ],
    ),
  );

  @override
  bool operator ==(Object other) =>
      other is WorkbenchVerbColumns &&
      other.verb == verb &&
      listEquals(other.labels, labels) &&
      listEquals(other.columnWidths, columnWidths) &&
      other.iconEdge == iconEdge &&
      other.rowWidth == rowWidth;

  @override
  int get hashCode => Object.hash(
    verb,
    Object.hashAll(labels),
    Object.hashAll(columnWidths),
    iconEdge,
    rowWidth,
  );
}

/// Hands the compact list's [WorkbenchVerbColumns] to its rows and headers.
class const WorkbenchVerbColumnsScope({
  required final WorkbenchVerbColumns columns,
  required super.child,
}) extends InheritedWidget {
  @override
  bool updateShouldNotify(WorkbenchVerbColumnsScope oldWidget) =>
      oldWidget.columns != columns;
}
