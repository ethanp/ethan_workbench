import 'dart:math' as math;

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'workbench_row_detail.dart';
import 'workbench_row_identity.dart';

/// A column of the project list, in the order a row shows them. Each one
/// stacks its cells, one target per line.
enum WorkbenchColumn({final String? _label, final String? _narrowLabel}) {
  source(),
  deploy(),
  backups(),
  run(label: 'DEBUG RUN', narrowLabel: 'RUN');

  /// Over the column in the list's header band.
  String get label => _label ?? name.toUpperCase();

  /// The header's label when the column is narrower than [label].
  String get narrowLabel => _narrowLabel ?? label;
}

/// How every row of the list places its name line and its columns. The
/// list uses the first arrangement that fits.
enum WorkbenchRowComposition() {
  /// The name in its own column, the columns beside it.
  table,

  /// The name across the row; the columns side by side under it.
  card,

  /// SOURCE and BACKUPS on a line of their own, with DEPLOY and RUN side by
  /// side under them, so a device's two cells still line up.
  tallCard,

  /// A tall card too narrow for that: BACKUPS takes a last line of its own.
  stackedCard;

  /// The lines of side-by-side columns, top to bottom.
  List<List<WorkbenchColumn>> lines(Iterable<WorkbenchColumn> columns) {
    final List<List<WorkbenchColumn>> planned = switch (this) {
      table || card => [WorkbenchColumn.values],
      tallCard => [
        [WorkbenchColumn.source, WorkbenchColumn.backups],
        [WorkbenchColumn.deploy, WorkbenchColumn.run],
      ],
      stackedCard => [
        [WorkbenchColumn.source],
        [WorkbenchColumn.deploy, WorkbenchColumn.run],
        [WorkbenchColumn.backups],
      ],
    };
    return [
      for (final line in planned)
        if (line.any(columns.contains)) line.whereL(columns.contains),
    ];
  }
}

/// A column's widths at one level of detail.
class const WorkbenchColumnWidths({
  /// Every cell of the column, and the column itself.
  required final double width,

  /// Room each cell gives its title (the widest title the column shows).
  required final double titleWidth,
}) {
  @override
  bool operator ==(Object other) =>
      other is WorkbenchColumnWidths &&
      other.width == width &&
      other.titleWidth == titleWidth;

  @override
  int get hashCode => Object.hash(width, titleWidth);
}

/// Where everything in a project list row goes: the [composition], the
/// details its cells show, and each column's width. Rows are as tall as
/// their tallest column of cells; a line of columns none of whose cells a
/// row has is left out of that row.
class const WorkbenchRowLayout({
  required final WorkbenchRowComposition composition,
  required final WorkbenchRowDetails details,

  /// A [WorkbenchRowComposition.table]'s name column. Cards give their name
  /// line the whole row.
  required final double identityWidth,
  required final double cellHeight,

  /// How far an app inside a repo group sits in from the group's header;
  /// zero when the list has no repo group.
  final double groupIndent = 0,

  /// The shown columns, in row order.
  required final Map<WorkbenchColumn, WorkbenchColumnWidths> columnWidths,
}) {
  /// An app's icon is this many cells tall: most of the row's usual stack
  /// of SOURCE, DEPLOY and RUN targets.
  static const double appIconCells = 2.55;

  double get appIconSize => cellHeight * appIconCells;

  /// Between the name column and a column, and between columns.
  static double get columnGap => ELayout.typeSize(14);

  /// Between the cells of one column.
  static double get cellGap => ELayout.typeSize(3);

  /// Between a card's name line and its columns, and between a tall card's
  /// lines of columns.
  static double get lineGap => ELayout.typeSize(6);

  static double get rowPadH => ELayout.typeSize(10);
  static double get rowPadV => ELayout.typeSize(5);

  /// The list's own side padding around its panel.
  static double listPadH({required bool compact}) =>
      compact ? ELayout.spaceSm : ELayout.spaceLg;

  /// The panel's outline around the rows.
  static const panelBorderWidth = 1.0;

  static double get panelRadius => ELayout.typeSize(10);

  /// Everything across the list that is not a row's content.
  static double listChromeWidth({required bool compact}) =>
      (listPadH(compact: compact) + panelBorderWidth + rowPadH) * 2;

  /// The list's layout, from the [WorkbenchRowLayoutScope] above [context].
  static WorkbenchRowLayout of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<WorkbenchRowLayoutScope>()!
      .layout;

  double widthOf(WorkbenchColumn column) => columnWidths[column]?.width ?? 0;

  /// Room each cell of [column] gives its title; null when the list has no
  /// such column.
  double? titleWidthIn(WorkbenchColumn column) =>
      columnWidths[column]?.titleWidth;

  /// Where a header's columns start: after the table's name column, or
  /// beside a card's icon.
  double get columnsIndent => switch (composition) {
    WorkbenchRowComposition.table => identityWidth + columnGap,
    WorkbenchRowComposition.card ||
    WorkbenchRowComposition.tallCard ||
    WorkbenchRowComposition.stackedCard =>
      appIconSize + WorkbenchRowIdentity.iconGap,
  };

  List<List<WorkbenchColumn>> get _lines =>
      composition.lines(columnWidths.keys);

  /// The cards of several lines are grids: cells above and below each other
  /// are equally wide.
  double _cellWidth(WorkbenchColumn column) {
    final List<WorkbenchColumn> sameWidth = switch (composition) {
      WorkbenchRowComposition.table || WorkbenchRowComposition.card => [column],
      WorkbenchRowComposition.tallCard => switch (column) {
        WorkbenchColumn.source || WorkbenchColumn.deploy => [
          WorkbenchColumn.source,
          WorkbenchColumn.deploy,
        ],
        WorkbenchColumn.backups ||
        WorkbenchColumn.run => [WorkbenchColumn.backups, WorkbenchColumn.run],
      },
      WorkbenchRowComposition.stackedCard =>
        column == WorkbenchColumn.run
            ? [column]
            : [
                WorkbenchColumn.source,
                WorkbenchColumn.deploy,
                WorkbenchColumn.backups,
              ],
    };
    return sameWidth.map(widthOf).reduce(math.max);
  }

  EAlignedColumns<WorkbenchColumn> get _alignedColumns => EAlignedColumns(
    widths: {
      for (final column in columnWidths.keys) column: _cellWidth(column),
    },
    gap: columnGap,
  );

  double get _linesWidth {
    final EAlignedColumns<WorkbenchColumn> columns = _alignedColumns;
    return _lines.map(columns.lineWidth).fold(0, math.max);
  }

  /// A card's name line and its columns share the room beside the icon.
  double get contentWidth => switch (composition) {
    WorkbenchRowComposition.table => identityWidth + columnGap + _linesWidth,
    WorkbenchRowComposition.card ||
    WorkbenchRowComposition.tallCard ||
    WorkbenchRowComposition.stackedCard => math.max(
      identityWidth,
      groupIndent + columnsIndent + _linesWidth,
    ),
  };

  /// [icon] is a square of [iconEdge] in the row's leading gutter,
  /// pushed in by [indent]; the name line and the columns are centered
  /// against it.
  Widget arrange({
    required Widget icon,
    required double iconEdge,
    double indent = 0,
    required Widget identity,
    required Map<WorkbenchColumn, List<Widget?>> cells,
  }) {
    final Map<WorkbenchColumn, Widget> targets = {};
    for (final MapEntry(key: column, value: lines) in cells.entries) {
      final visible = _withoutTrailingBlanks(lines);
      if (visible.isNotEmpty) targets[column] = _cellStack(column, visible);
    }
    // Taller when the identity has a second line.
    final Widget nameLine = ConstrainedBox(
      constraints: BoxConstraints(minHeight: cellHeight),
      child: Align(
        alignment: Alignment.centerLeft,
        heightFactor: 1,
        child: identity,
      ),
    );
    final Widget row = composition == WorkbenchRowComposition.table
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(
                width: identityWidth,
                child: _besideIcon(icon, iconEdge, indent, nameLine),
              ),
              SizedBox(width: columnGap),
              _centeredAgainst(iconEdge, _columns(targets)),
            ],
          )
        : _besideIcon(
            icon,
            iconEdge,
            indent,
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                nameLine,
                if (targets.isNotEmpty) ...[
                  SizedBox(height: lineGap),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: _columns(targets),
                  ),
                ],
              ],
            ),
          );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: rowPadH, vertical: rowPadV),
      child: row,
    );
  }

  Widget _besideIcon(
    Widget icon,
    double iconEdge,
    double indent,
    Widget content,
  ) {
    return Padding(
      padding: EdgeInsets.only(left: indent),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(width: iconEdge, height: iconEdge, child: icon),
          SizedBox(width: WorkbenchRowIdentity.iconGap),
          Expanded(child: _centeredAgainst(iconEdge, content)),
        ],
      ),
    );
  }

  Widget _centeredAgainst(double iconEdge, Widget content) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: iconEdge),
    child: Align(alignment: Alignment.centerLeft, child: content),
  );

  Widget arrangeHeaderLabels({
    required Widget projectLabel,
    required Widget Function(WorkbenchColumn column) columnLabel,
  }) => Padding(
    padding: EdgeInsets.symmetric(horizontal: rowPadH),
    child: _nameAndTargets(
      composition == WorkbenchRowComposition.table ? projectLabel : null,
      {for (final column in columnWidths.keys) column: columnLabel(column)},
    ),
  );

  Widget _nameAndTargets(Widget? name, Map<WorkbenchColumn, Widget> targets) {
    final Widget columns = _columns(targets);
    if (composition == WorkbenchRowComposition.table) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: identityWidth, child: name),
          SizedBox(width: columnGap),
          columns,
        ],
      );
    }
    return Padding(
      padding: EdgeInsets.only(left: columnsIndent),
      child: columns,
    );
  }

  Widget _columns(Map<WorkbenchColumn, Widget> targets) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (lineIndex, line)
            in _lines
                .where((line) => line.any(targets.containsKey))
                .indexed) ...[
          if (lineIndex > 0) SizedBox(height: lineGap),
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: _alignedColumns.line(line, targets),
          ),
        ],
      ],
    );
  }

  Widget _cellStack(WorkbenchColumn column, List<Widget?> cells) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (index, cell) in cells.indexed) ...[
          if (index > 0) SizedBox(height: cellGap),
          SizedBox(width: _cellWidth(column), height: cellHeight, child: cell),
        ],
      ],
    );
  }

  static List<Widget?> _withoutTrailingBlanks(List<Widget?> cells) {
    var end = cells.length;
    while (end > 0 && cells[end - 1] == null) {
      end--;
    }
    return cells.sublist(0, end);
  }

  @override
  bool operator ==(Object other) =>
      other is WorkbenchRowLayout &&
      other.composition == composition &&
      other.details == details &&
      other.identityWidth == identityWidth &&
      other.cellHeight == cellHeight &&
      other.groupIndent == groupIndent &&
      mapEquals(other.columnWidths, columnWidths);

  @override
  int get hashCode => Object.hash(
    composition,
    details,
    identityWidth,
    cellHeight,
    groupIndent,
    Object.hashAll(columnWidths.entries.map((entry) => entry.value)),
  );
}

/// Hands the list's one [WorkbenchRowLayout] to its rows and headers.
class const WorkbenchRowLayoutScope({
  required final WorkbenchRowLayout layout,
  required super.child,
}) extends InheritedWidget {
  @override
  bool updateShouldNotify(WorkbenchRowLayoutScope oldWidget) =>
      oldWidget.layout != layout;
}
