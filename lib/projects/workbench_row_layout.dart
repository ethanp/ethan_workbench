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
  final double cardIndent = 0,

  /// The shown columns, in row order.
  required final Map<WorkbenchColumn, WorkbenchColumnWidths> columnWidths,
}) {
  double get actionHeight => math.max(cellHeight, minimumTargetSize);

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

  /// The action columns start after the table identity or in the card's
  /// available leading gutter.
  double get columnsIndent => switch (composition) {
    WorkbenchRowComposition.table => identityWidth + columnGap,
    WorkbenchRowComposition.card ||
    WorkbenchRowComposition.tallCard => cardIndent,
  };

  List<List<WorkbenchColumn>> get _stacks =>
      composition.stacks(columnWidths.keys);

  double _stackWidth(List<WorkbenchColumn> stack) =>
      stack.map(widthOf).reduce(math.max);

  double get contentWidth =>
      columnsIndent +
      _stacks.map(_stackWidth).reduce((a, b) => a + columnGap + b);

  /// A card's identity has the whole first line. Use surplus to show its
  /// full name before giving space to an incidental queue.
  double get naturalWidth => math.max(
    identityWidth,
    contentWidth +
        (composition == WorkbenchRowComposition.table
            ? 0
            : _preferredCardIndent - cardIndent),
  );

  double get _preferredCardIndent => cellHeight + WorkbenchRowIdentity.leadGap;

  /// Keep the app icon in a leading gutter. Give up this whitespace before
  /// shortening a label or changing the arrangement.
  WorkbenchRowLayout fitCardIndent(double rowWidth) {
    if (composition == WorkbenchRowComposition.table) return this;
    final indent = (rowWidth - contentWidth + cardIndent).clamp(
      0.0,
      _preferredCardIndent,
    );
    if (indent == cardIndent) return this;
    return WorkbenchRowLayout(
      composition: composition,
      details: details,
      identityWidth: identityWidth,
      cellHeight: cellHeight,
      minimumTargetSize: minimumTargetSize,
      columnWidths: columnWidths,
      cardIndent: indent,
    );
  }

  Widget arrange({
    required Widget identity,
    required Map<WorkbenchColumn, List<Widget?>> cells,
  }) {
    final Map<WorkbenchColumn, Widget> targets = {};
    for (final MapEntry(key: column, value: lines) in cells.entries) {
      final visible = _withoutTrailingBlanks(lines);
      if (visible.isNotEmpty) targets[column] = _cellStack(column, visible);
    }
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: rowPadH, vertical: rowPadV),
      child: _nameAndTargets(
        SizedBox(height: cellHeight, child: identity),
        targets,
      ),
    );
  }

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
    final columns = Row(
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
                  SizedBox(width: widthOf(column), child: targets[column]),
                ],
              ],
            ),
          ),
        ],
      ],
    );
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?name,
        if (targets.isNotEmpty) ...[
          if (name != null) SizedBox(height: lineGap),
          Padding(
            padding: EdgeInsets.only(left: columnsIndent),
            child: columns,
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
          SizedBox(width: widthOf(column), height: actionHeight, child: cell),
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
      other.cardIndent == cardIndent &&
      mapEquals(other.columnWidths, columnWidths);

  @override
  int get hashCode => Object.hash(
    composition,
    details,
    identityWidth,
    cellHeight,
    minimumTargetSize,
    cardIndent,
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
