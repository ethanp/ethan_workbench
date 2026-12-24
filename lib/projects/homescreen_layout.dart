import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'workbench_row_columns.dart';
import 'workbench_row_detail.dart';
import 'workbench_row_layout.dart';

/// Allocates the list at the natural width of its preferred arrangement. A
/// compact screen gives up icon size before it gives up a label, and with
/// nothing beside the list gives the list the whole width.
class const HomescreenLayout._({
  required final WorkbenchRowLayout rows,
  required final double listWidth,
  required final double listContentWidth,
  required final double sidePanelWidth,
}) {
  /// A compact screen drops a label rather than shrink app icons further.
  static const _smallestCompactIconCells = 1.5;

  factory of({
    required double screenWidth,
    required WorkbenchRowColumns columns,
    required bool compact,
    required TextScaler textScaler,
    required BoxConstraints sidePanelWidths,
    required bool detailOpen,
  }) {
    final double chrome = WorkbenchRowLayout.listChromeWidth(compact: compact);
    final double besidePanel = screenWidth - sidePanelWidths.minWidth;
    WorkbenchRowLayout? preferred;
    WorkbenchRowLayout? narrowest;
    for (final rows in columns.layouts(textScaler)) {
      if (narrowest == null || rows.contentWidth < narrowest.contentWidth) {
        narrowest = rows;
      }
      final double width = rows.contentWidth + chrome;
      final WorkbenchRowLayout onScreen = compact
          ? rows.fitIconToWidth(screenWidth - chrome)
          : rows;
      if (onScreen.contentWidth + chrome <= screenWidth &&
          (!compact || onScreen.iconCells >= _smallestCompactIconCells)) {
        preferred ??= onScreen;
      }

      if (detailOpen && rows.details == WorkbenchRowDetails.all) {
        if (width <= besidePanel) {
          return HomescreenLayout._allocate(
            rows,
            chrome,
            screenWidth,
            besidePanel,
            sidePanelWidths,
            compact: compact,
          );
        }
      } else if (preferred != null) {
        break;
      }
    }
    return HomescreenLayout._allocate(
      preferred ?? narrowest!,
      chrome,
      screenWidth,
      screenWidth,
      detailOpen ? const BoxConstraints.tightFor(width: 0) : sidePanelWidths,
      compact: compact,
    );
  }

  factory _allocate(
    WorkbenchRowLayout rows,
    double chrome,
    double screenWidth,
    double listBudget,
    BoxConstraints panel, {
    required bool compact,
  }) {
    final double naturalWidth = math.min(
      rows.contentWidth + chrome,
      listBudget,
    );
    final double spare = screenWidth - naturalWidth;
    final double sidePanelWidth = spare >= panel.minWidth
        ? panel.constrainWidth(spare)
        : 0;
    final bool fillsScreen = compact && sidePanelWidth == 0;
    final double listWidth = fillsScreen ? screenWidth : naturalWidth;
    final WorkbenchRowLayout fitted = rows.fitIconToWidth(listWidth - chrome);
    return HomescreenLayout._(
      rows: fillsScreen ? fitted.shareWidthEvenly(listWidth - chrome) : fitted,
      listWidth: listWidth,
      listContentWidth: math.max(listWidth, rows.contentWidth + chrome),
      sidePanelWidth: sidePanelWidth,
    );
  }

  bool get showsSidePanel => sidePanelWidth > 0;
}
