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
    showSource: true,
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
}
