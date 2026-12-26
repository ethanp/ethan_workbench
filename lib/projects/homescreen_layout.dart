import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'workbench_row_columns.dart';
import 'workbench_row_detail.dart';
import 'workbench_row_layout.dart';
import 'workbench_verb_columns.dart';

/// Allocates the table at the natural width of its preferred arrangement,
/// beside the side panel when there is room. A compact screen lists one verb
/// at a time instead ([WorkbenchVerbColumns]).
class const HomescreenLayout._({
  required final WorkbenchRowLayout rows,
  required final double listWidth,
  required final double listContentWidth,
  required final double sidePanelWidth,
}) {
  factory of({
    required double screenWidth,
    required WorkbenchRowColumns columns,
    required TextScaler textScaler,
    required BoxConstraints sidePanelWidths,
    required bool detailOpen,
  }) {
    final double chrome = WorkbenchRowLayout.listChromeWidth(compact: false);
    final double besidePanel = screenWidth - sidePanelWidths.minWidth;
    WorkbenchRowLayout? preferred;
    WorkbenchRowLayout? narrowest;
    for (final rows in columns.layouts(textScaler)) {
      if (narrowest == null || rows.contentWidth < narrowest.contentWidth) {
        narrowest = rows;
      }
      final double width = rows.contentWidth + chrome;
      if (width <= screenWidth) preferred ??= rows;

      if (detailOpen && rows.details == WorkbenchRowDetails.all) {
        if (width <= besidePanel) {
          return HomescreenLayout._allocate(
            rows,
            chrome,
            screenWidth,
            besidePanel,
            sidePanelWidths,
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
    );
  }

  factory _allocate(
    WorkbenchRowLayout rows,
    double chrome,
    double screenWidth,
    double listBudget,
    BoxConstraints panel,
  ) {
    final double listWidth = math.min(rows.contentWidth + chrome, listBudget);
    final double spare = screenWidth - listWidth;
    return HomescreenLayout._(
      rows: rows,
      listWidth: listWidth,
      listContentWidth: rows.contentWidth + chrome,
      sidePanelWidth: spare >= panel.minWidth ? panel.constrainWidth(spare) : 0,
    );
  }

  bool get showsSidePanel => sidePanelWidth > 0;
}
