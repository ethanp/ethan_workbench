import 'dart:math' as math;

import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/projects/homescreen_layout.dart';
import 'package:workbench/projects/homescreen_side_panel_selection.dart';
import 'package:workbench/deploy/deploy_queue_panel.dart';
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
    compact: false,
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
    expect(compositions, WorkbenchRowComposition.values);
    expect(at(lastWidth).rows.widthOf(WorkbenchColumn.source), greaterThan(0));
  });

  test('a queue uses only leftover width at either side of its threshold', () {
    final fullList = at(2000).listWidth;
    const queue = DeployQueuePanel.queueOnlyWidth;
    for (final width in [
      fullList - 1,
      fullList + queue - 1,
      fullList + queue,
      fullList + queue + 100,
    ]) {
      final idle = at(width);
      final queued = at(width, panelMinimum: queue);
      expect(queued.rows, idle.rows);
      expect(queued.listWidth, idle.listWidth);
      expect(
        queued.sidePanelWidth,
        width >= fullList + queue ? width - fullList : 0.0,
      );
    }
  });

  test(
    'details can recompose a full-detail list and require their minimum width',
    () {
      final detail = HomescreenSidePanelSelection.jobWidths.minWidth;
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
  test('a phone-width list fills the screen, keeping deploy ages', () {
    const phone = WorkbenchRowColumns(
      platforms: WorkbenchTestList.platforms,
      entries: [],
      canRunLocally: true,
    );
    for (final (double width, double textSize) in [
      (375, 1),
      (393, 1),
      (430, 1),
      (430, 21 / 17),
    ]) {
      final layout = HomescreenLayout.of(
        screenWidth: width,
        columns: phone,
        compact: true,
        textScaler: TextScaler.linear(textSize),
        sidePanelWidths: const BoxConstraints.tightFor(width: 0),
        detailOpen: false,
      );
      final rows = layout.rows;
      expect(rows.details.shows(WorkbenchRowDetail.deployAges), isTrue);
      expect(rows.iconCells, greaterThanOrEqualTo(1.5));
      expect(layout.listWidth, width);
      expect(layout.listContentWidth, width);
      expect(
        rows.columnsIndent +
            rows.widthOf(WorkbenchColumn.deploy) +
            WorkbenchRowLayout.columnGap +
            rows.widthOf(WorkbenchColumn.run),
        closeTo(
          width - WorkbenchRowLayout.listChromeWidth(compact: true),
          0.01,
        ),
      );
      // Equal shares, except a column that needs more keeps just that.
      final natural = phone
          .layouts(TextScaler.linear(textSize))
          .firstWhere((candidate) => candidate.details == rows.details);
      final [narrower, wider] = [WorkbenchColumn.deploy, WorkbenchColumn.run]
        ..sort((a, b) => rows.widthOf(a).compareTo(rows.widthOf(b)));
      if (rows.widthOf(wider) - rows.widthOf(narrower) > 0.01) {
        expect(
          rows.widthOf(wider),
          wider == WorkbenchColumn.run
              ? natural.widthOf(wider)
              // SOURCE stacks under DEPLOY and is as wide as it.
              : math.max(
                  natural.widthOf(WorkbenchColumn.deploy),
                  natural.widthOf(WorkbenchColumn.source),
                ),
          reason: 'at $width',
        );
      }
    }
  });
}
