import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_workbench/commit/uncommitted_change_counts.dart';
import 'package:ethan_workbench/deploy/deploy_platform.dart';
import 'package:ethan_workbench/projects/project_workbench_row.dart';
import 'package:ethan_workbench/projects/workbench_row_source_column.dart';
import 'package:ethan_workbench/projects/workbench_project.dart';
import 'package:ethan_workbench/projects/workbench_row_layout.dart';
import 'package:ethan_workbench/run/local_run_state.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The text size the meSim simulator is set to.
const _meSimTextScaler = TextScaler.linear(1.235);

void main() {
  setUpAll(ETheme.loadFontsForWidgetTests);

  const columns = WorkbenchRowColumns(
    platforms: [DeployPlatform.ios, DeployPlatform.macos],
    canRunLocally: true,
    showSource: true,
  );
  final changedBoth = WorkbenchProject(
    projectId: 'ethan_workbench',
    name: 'ethan_workbench',
    path: '/tmp/ethan_workbench',
    platforms: const {DeployPlatform.macos, DeployPlatform.ios},
    lastDeployedAt: {
      DeployPlatform.ios: DateTime.now().subtract(const Duration(hours: 4)),
      DeployPlatform.macos: DateTime.now().subtract(const Duration(days: 1)),
    },
    sourceStatus: const {
      DeployPlatform.ios: DeploySourceStatus.changed,
      DeployPlatform.macos: DeploySourceStatus.changed,
    },
  );
  final iosOnlyChanged = WorkbenchProject(
    projectId: 'health_notes',
    name: 'health_notes',
    path: '/tmp/health_notes',
    platforms: const {DeployPlatform.ios},
    lastDeployedAt: {
      DeployPlatform.ios: DateTime.now().subtract(const Duration(days: 1)),
    },
    sourceStatus: const {DeployPlatform.ios: DeploySourceStatus.changed},
  );

  Widget row(WorkbenchProject project, {UncommittedChangeCounts? counts}) =>
      ProjectWorkbenchRow(
        project: project,
        columns: columns,
        platforms: columns.platforms,
        runStateFor: (_) => LocalRunState.idle,
        source: WorkbenchRowSourceColumn(
          showLineAge: true,
          lineAgeSubtitle: '26.1k',
          onLineAge: () {},
          showCommit: true,
          uncommittedChanges: counts ?? UncommittedChangeCounts.clean,
          onCommit: () {},
        ),
        onDeploy: (_) {},
        onRun: (_) {},
        onStopRun: (_) {},
        onOpenOngoingDeploy: () {},
      );

  testWidgets('no row text truncates at any window width', (tester) async {
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    for (var windowWidth = 1600.0; windowWidth >= 360; windowWidth -= 25) {
      tester.view.physicalSize = Size(windowWidth, 500) * 3;
      await tester.pumpWidget(
        MaterialApp(
          theme: ETheme.material3Dark,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: _meSimTextScaler),
            child: child!,
          ),
          home: Scaffold(
            body: Column(
              children: [
                row(
                  changedBoth,
                  counts: const UncommittedChangeCounts(
                    added: 758,
                    removed: 2104,
                    isClean: false,
                  ),
                ),
                row(iosOnlyChanged),
              ],
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull, reason: 'at $windowWidth px');
      final List<String> truncated = [
        for (final RenderParagraph paragraph in tester.renderObjectList(
          find.byType(RichText),
        ))
          if (paragraph.didExceedMaxLines) paragraph.text.toPlainText(),
      ];
      expect(truncated, isEmpty, reason: 'at $windowWidth px');
    }
  });
}
