import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/projects/homescreen_layout.dart';
import 'package:workbench/projects/run_side_panel_selection.dart';
import 'package:workbench/projects/project_list_entry.dart';
import 'package:workbench/projects/workbench_project.dart';
import 'package:workbench/projects/workbench_row_columns.dart';
import 'package:workbench/projects/workbench_row_detail.dart';
import 'package:workbench/projects/workbench_row_layout.dart';

import 'support/workbench_test_list.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(ETheme.loadAssetsForWidgetTests);
  const columns = WorkbenchRowColumns(
    platforms: WorkbenchTestList.platforms,
    entries: [
      SingleProjectEntry(
        WorkbenchProject(
          projectId: 'app',
          name: 'Long project name',
          path: '/app',
          platforms: {},
        ),
      ),
    ],
    canRunLocally: true,
  );
  HomescreenLayout at(
    double width, {
    double panelMinimum = 0,
    bool detailOpen = false,
  }) => HomescreenLayout.of(
    screenWidth: width,
    columns: columns,
    textScaler: TextScaler.noScaling,
    sidePanelWidths: panelMinimum == 0
        ? const BoxConstraints.tightFor(width: 0)
        : BoxConstraints(minWidth: panelMinimum),
    detailOpen: detailOpen,
  );
  test('choose the first fitting composition and keep full detail through all three', () {
    final candidates = columns.layouts(TextScaler.noScaling).toList();
    final chrome = WorkbenchRowLayout.listChromeWidth(compact: false);
    final compositions = <WorkbenchRowComposition>[];
    var lastWidth = double.infinity;
    for (final candidate in candidates) {
      final width = candidate.contentWidth + chrome;
      if (width >= lastWidth) continue;
      lastWidth = width;
      final layout = at(width);
      expect(layout.listWidth, lessThanOrEqualTo(width));
      expect(layout.rows, candidate);
      if (candidate.details == WorkbenchRowDetails.all) {
        compositions.add(candidate.composition);
      }
      if (candidate.contentWidth > candidates.last.contentWidth) {
        expect(at(width - 1).rows, isNot(candidate));
      }
    }
    // No backup column is wider than its RUN column here, so no third line.
    expect(compositions, [
      WorkbenchRowComposition.table,
      WorkbenchRowComposition.card,
      WorkbenchRowComposition.tallCard,
    ]);
    expect(at(lastWidth).rows.widthOf(WorkbenchColumn.source), greaterThan(0));
  });

  test(
    'a folded run uses only leftover width at either side of its threshold',
    () {
      final fullList = at(2000).listWidth;
      const strip = RunSidePanelSelection.foldedWidth;
      for (final width in [
        fullList - 1,
        fullList + strip - 1,
        fullList + strip,
        fullList + strip + 100,
      ]) {
        final idle = at(width);
        final folded = at(width, panelMinimum: strip);
        expect(folded.rows, idle.rows);
        expect(folded.listWidth, idle.listWidth);
        expect(
          folded.sidePanelWidth,
          width - idle.listWidth >= strip ? width - idle.listWidth : 0.0,
        );
      }
    },
  );

  test(
    'details can recompose a full-detail list and require their minimum width',
    () {
      final detail = RunSidePanelSelection.runWidths.minWidth;
      final narrowestFull = columns
          .layouts(TextScaler.noScaling)
          .lastWhere((rows) => rows.details == WorkbenchRowDetails.all);
      final threshold =
          detail +
          narrowestFull.contentWidth +
          WorkbenchRowLayout.listChromeWidth(compact: false);
      final beside = at(threshold, panelMinimum: detail, detailOpen: true);
      expect(beside.rows, narrowestFull);
      expect(beside.sidePanelWidth, detail);
      final below = at(threshold - 1, panelMinimum: detail, detailOpen: true);
      expect(below.showsSidePanel, isFalse);
      expect(below.rows, at(threshold - 1).rows);
    },
  );
}
