import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';

import 'support/workbench_test_list.dart';

import 'package:workbench/commit/uncommitted_change_counts.dart';
import 'package:workbench/projects/workbench_row_source_column.dart';
import 'package:workbench/projects/project_list_entry.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/projects/project_workbench_row.dart';
import 'package:workbench/projects/workbench_column_headers.dart';
import 'package:workbench/projects/workbench_project.dart';
import 'package:workbench/run/flutter_run_device.dart';
import 'package:workbench/run/local_run_state.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Nothing in the project list may be cut off on the phone, so this renders
/// the list at the meSim screen size and compares it with a golden.
void main() {
  setUpAll(ETheme.loadAssetsForWidgetTests);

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
      platforms: WorkbenchTestList.platforms,
      runStateFor: (device) => device == runningOn
          ? const LocalRunState(
              status: LocalRunStatus.running,
              log: '',
              readyForKeyCommands: true,
            )
          : LocalRunState.idle,
      source: const WorkbenchRowSourceColumn(
        changesScope: WorkbenchSourceChangesScope.repo,
        changes: UncommittedChangeCounts(added: 12, removed: 3, isClean: false),
        lineAgeSubtitle: '10.8k',
      ),
      ongoingDeployRemaining: () => null,
      onDeploy: (_) {},
      onRun: (_) {},
      onStopRun: (_) {},
      onOpenOngoingDeploy: () {},
    );
  }

  testWidgets('project list fits the meSim screen without cutting off text', (
    tester,
  ) async {
    EScreenFixture.ethansIphone.apply(tester);
    final projects = [
      project(
        'books',
        platforms: {DeployPlatform.ios},
        sourceStatus: DeploySourceStatus.changed,
      ),
      project(
        'workbench',
        platforms: {DeployPlatform.ios, DeployPlatform.macos},
        sourceStatus: DeploySourceStatus.changed,
      ),
      project(
        'stocks',
        platforms: {DeployPlatform.ios, DeployPlatform.macos},
        sourceStatus: DeploySourceStatus.unchanged,
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: ETheme.material3Dark,
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: WorkbenchTestList(
            entries: projects.map(SingleProjectEntry.new).toList(),
            children: [
              const WorkbenchColumnHeaders(),
              for (final (index, app) in projects.indexed)
                row(
                  app,
                  runningOn: [
                    null,
                    FlutterRunDevice.meSim,
                    FlutterRunDevice.iphone,
                  ][index],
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
