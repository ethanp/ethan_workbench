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
  deploy(),
  run(label: 'DEBUG RUN', narrowLabel: 'RUN'),
  source();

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

  /// SOURCE follows DEPLOY in the first stack, with RUN alongside.
  tallCard;

  List<List<WorkbenchColumn>> stacks(Iterable<WorkbenchColumn> columns) {
    if (this == tallCard) {
      return [
        columns.whereL((column) => column != WorkbenchColumn.run),
        if (columns.contains(WorkbenchColumn.run)) [WorkbenchColumn.run],
      ];
    }
    return columns.mapL((column) => [column]);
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
  required final double minimumTargetSize,

  /// How far an app inside a repo group sits in from the group's header;
  /// zero when the list has no repo group.
  final double groupIndent = 0,

  /// How many cells tall the app icon is: [appIconCells] unless
  /// [fitIconToWidth] gave some of its gutter back. One cell is as small
  /// as it gets, and a card then puts its columns under the name line
  /// instead of beside the icon.
  final double iconCells = appIconCells,

  /// The shown columns, in row order.
  required final Map<WorkbenchColumn, WorkbenchColumnWidths> columnWidths,
}) {
  double get actionHeight => math.max(cellHeight, minimumTargetSize);

  /// An app's icon is this many cells tall: most of the row's usual stack
  /// of DEPLOY, RUN and SOURCE targets.
  static const double appIconCells = 2.55;

  double get appIconSize => cellHeight * iconCells;

  bool get _columnsUnderIcon => iconCells <= 1;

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
    WorkbenchRowComposition.card || WorkbenchRowComposition.tallCard =>
      _columnsUnderIcon ? 0 : appIconSize + WorkbenchRowIdentity.iconGap,
  };

  List<List<WorkbenchColumn>> get _stacks =>
      composition.stacks(columnWidths.keys);

  double _stackWidth(List<WorkbenchColumn> stack) =>
      stack.map(widthOf).reduce(math.max);

  /// Cells fill their stack, so SOURCE lines are as wide as the DEPLOY
  /// lines above them.
  double _cellWidth(WorkbenchColumn column) =>
      _stackWidth(_stacks.firstWhere((stack) => stack.contains(column)));

  double get _stacksWidth =>
      _stacks.map(_stackWidth).reduce((a, b) => a + columnGap + b);

  /// A card's name line and its columns share the room beside the icon.
  double get contentWidth => switch (composition) {
    WorkbenchRowComposition.table => identityWidth + columnGap + _stacksWidth,
    WorkbenchRowComposition.card ||
    WorkbenchRowComposition.tallCard => math.max(
      identityWidth - (cellHeight * appIconCells - appIconSize),
      (_columnsUnderIcon ? 0 : groupIndent) + columnsIndent + _stacksWidth,
    ),
  };

  /// Give up icon size before shortening a label or changing the
  /// arrangement, down to an icon as tall as the name line. A table's
  /// name column is fixed, so it keeps its icon.
  WorkbenchRowLayout fitIconToWidth(double rowWidth) {
    if (composition == WorkbenchRowComposition.table) return this;
    final double edge = (appIconSize - (contentWidth - rowWidth)).clamp(
      cellHeight,
      cellHeight * appIconCells,
    );
    if (edge == appIconSize) return this;
    return _resized(iconCells: edge / cellHeight, columnWidths: columnWidths);
  }

  /// Widen the columns until a row is [rowWidth] wide, evening them out:
  /// the narrowest grow first, so they end up equal unless one already
  /// needs more than an equal share. Never narrows a column.
  WorkbenchRowLayout shareWidthEvenly(double rowWidth) {
    final double besideColumns = composition == WorkbenchRowComposition.table
        ? columnsIndent
        : columnsIndent + (_columnsUnderIcon ? 0 : groupIndent);
    final List<List<WorkbenchColumn>> widestFirst = _stacks
      ..sort((a, b) => _stackWidth(b).compareTo(_stackWidth(a)));
    var unshared = rowWidth - besideColumns - columnGap * (_stacks.length - 1);
    final Map<WorkbenchColumn, WorkbenchColumnWidths> shared = {};
    for (final (index, stack) in widestFirst.indexed) {
      final double width = math.max(
        _stackWidth(stack),
        unshared / (widestFirst.length - index),
      );
      unshared -= width;
      for (final column in stack) {
        shared[column] = WorkbenchColumnWidths(
          width: width,
          titleWidth: columnWidths[column]!.titleWidth,
        );
      }
    }
    return _resized(
      iconCells: iconCells,
      columnWidths: {
        for (final column in columnWidths.keys) column: shared[column]!,
      },
    );
  }

  WorkbenchRowLayout _resized({
    required double iconCells,
    required Map<WorkbenchColumn, WorkbenchColumnWidths> columnWidths,
  }) => WorkbenchRowLayout(
    composition: composition,
    details: details,
    identityWidth: identityWidth,
    cellHeight: cellHeight,
    minimumTargetSize: minimumTargetSize,
    groupIndent: groupIndent,
    iconCells: iconCells,
    columnWidths: columnWidths,
  );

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
    final Widget nameLine = SizedBox(height: cellHeight, child: identity);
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
        : _columnsUnderIcon
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _besideIcon(icon, iconEdge, indent, nameLine),
              if (targets.isNotEmpty) ...[
                SizedBox(height: lineGap),
                Align(
                  alignment: Alignment.centerLeft,
                  child: _columns(targets),
                ),
              ],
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
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, stack) in _stacks.indexed) ...[
          if (index > 0) SizedBox(width: columnGap),
          SizedBox(
            width: _stackWidth(stack),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, column)
                    in stack.where(targets.containsKey).indexed) ...[
                  if (i > 0) SizedBox(height: lineGap),
                  SizedBox(width: _cellWidth(column), child: targets[column]),
                ],
              ],
            ),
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
          SizedBox(
            width: _cellWidth(column),
            height: actionHeight,
            child: cell,
          ),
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
      other.minimumTargetSize == minimumTargetSize &&
      other.groupIndent == groupIndent &&
      other.iconCells == iconCells &&
      mapEquals(other.columnWidths, columnWidths);

  @override
  int get hashCode => Object.hash(
    composition,
    details,
    identityWidth,
    cellHeight,
    minimumTargetSize,
    groupIndent,
    iconCells,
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
