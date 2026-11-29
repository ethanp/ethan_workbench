import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_workbench/commit/uncommitted_change_counts.dart';
import 'package:ethan_workbench/deploy/deploy_platform.dart';
import 'package:ethan_workbench/projects/project_workbench_row.dart';
import 'package:ethan_workbench/projects/workbench_column_headers.dart';
import 'package:ethan_workbench/projects/workbench_project.dart';
import 'package:ethan_workbench/projects/workbench_row_layout.dart';
import 'package:ethan_workbench/projects/workbench_row_source_column.dart';
import 'package:ethan_workbench/run/flutter_run_device.dart';
import 'package:ethan_workbench/run/local_run_state.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The meSim simulator's screen in logical points (1290x2796 at 3x), with the
/// text size the simulator is set to.
const _meSimScreenSize = Size(430, 932);
const _meSimTextScaler = TextScaler.linear(1.235);

/// Nothing in the project list may be cut off on the phone, so this renders
/// the list at the meSim screen size and compares it with a golden.
void main() {
  setUpAll(ETheme.loadFontsForWidgetTests);

  const columns = WorkbenchRowColumns(
    platforms: [DeployPlatform.ios, DeployPlatform.macos],
    canRunLocally: true,
    showSource: false,
  );

  WorkbenchProject project(
    String name, {
    required Set<DeployPlatform> platforms,
    required DeploySourceStatus sourceStatus,
  }) => WorkbenchProject(
    projectId: name,
    name: name,
    path: '/tmp/$name',
    platforms: platforms,
    lastDeployedAt: {
      for (final DeployPlatform platform in platforms)
        platform: DateTime.now().subtract(const Duration(hours: 7)),
    },
    sourceStatus: {
      for (final DeployPlatform platform in platforms) platform: sourceStatus,
    },
  );

  Widget row(WorkbenchProject workbenchProject, {FlutterRunDevice? runningOn}) {
    return ProjectWorkbenchRow(
      project: workbenchProject,
      columns: columns,
      platforms: columns.platforms,
      runStateFor: (device) => device == runningOn
          ? const LocalRunState(
              status: LocalRunStatus.running,
              log: '',
              readyForKeyCommands: true,
            )
          : LocalRunState.idle,
      source: WorkbenchRowSourceColumn(
        showLineAge: false,
        lineAgeSubtitle: '',
        onLineAge: () {},
        showCommit: false,
        uncommittedChanges: UncommittedChangeCounts.clean,
        onCommit: () {},
      ),
      onDeploy: (_) {},
      onRun: (_) {},
      onStopRun: (_) {},
      onOpenOngoingDeploy: () {},
    );
  }

  testWidgets('project list fits the meSim screen without cutting off text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = _meSimScreenSize * 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ETheme.material3Dark,
        debugShowCheckedModeBanner: false,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: _meSimTextScaler),
          child: child!,
        ),
        home: Scaffold(
          body: Column(
            children: [
              const WorkbenchColumnHeaders(columns: columns),
              row(
                project(
                  'book_track',
                  platforms: {DeployPlatform.ios},
                  sourceStatus: DeploySourceStatus.changed,
                ),
              ),
              row(
                project(
                  'ethan_workbench',
                  platforms: {DeployPlatform.ios, DeployPlatform.macos},
                  sourceStatus: DeploySourceStatus.changed,
                ),
                runningOn: FlutterRunDevice.meSim,
              ),
              row(
                project(
                  'stock_compare',
                  platforms: {DeployPlatform.ios, DeployPlatform.macos},
                  sourceStatus: DeploySourceStatus.unchanged,
                ),
                runningOn: FlutterRunDevice.iphone,
              ),
            ],
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final List<String> truncated = [
      for (final RenderParagraph paragraph in tester.renderObjectList(
        find.byType(RichText),
      ))
        if (paragraph.didExceedMaxLines) paragraph.text.toPlainText(),
    ];
    expect(truncated, isEmpty);
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/project_list_me_sim.png'),
    );
  });
}
