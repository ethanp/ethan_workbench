import 'package:clock/clock.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/backups/sync_database_backup.dart';
import 'package:workbench/commit/uncommitted_change_counts.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/projects/project_list_entry.dart';
import 'package:workbench/projects/project_workbench_row.dart';
import 'package:workbench/projects/workbench_column_headers.dart';
import 'package:workbench/projects/workbench_project.dart';
import 'package:workbench/projects/workbench_repo_group.dart';
import 'package:workbench/projects/workbench_row_cell.dart';
import 'package:workbench/projects/workbench_row_source_column.dart';
import 'package:workbench/run/flutter_run_device.dart';
import 'package:workbench/run/local_run_state.dart';

import 'support/workbench_test_list.dart';

void main() {
  setUpAll(ETheme.loadAssetsForWidgetTests);
  const finances = WorkbenchProject(
    projectId: 'finances',
    name: 'finances',
    path: '/tmp/finances',
    platforms: {DeployPlatform.macos, DeployPlatform.ios},
    sourceStatus: {DeployPlatform.ios: DeploySourceStatus.changed},
  );
  const workouts = WorkbenchProject(
    projectId: 'workouts',
    name: 'workouts',
    path: '/tmp/workouts',
    platforms: {DeployPlatform.ios},
  );
  const group = RepoGroupEntry(
    gitRoot: '/tmp/monorepo',
    projects: [finances, workouts],
  );

  WorkbenchRowSourceColumn source(bool grouped) => WorkbenchRowSourceColumn(
    changesScope: grouped
        ? WorkbenchSourceChangesScope.appFolder
        : WorkbenchSourceChangesScope.repo,
    changes: const UncommittedChangeCounts(
      added: 12,
      removed: 3,
      isClean: false,
    ),
    lineAgeSubtitle: grouped ? null : '40k',
    onChangesSelected: () {},
    onLineAge: () {},
  );

  Widget row(WorkbenchProject project, [WorkbenchRepoGroupGuide? guide]) =>
      ProjectWorkbenchRow(
        key: ValueKey(project.projectId),
        project: project,
        repoGroupGuide: guide,
        platforms: WorkbenchTestList.platforms,
        runStateFor: (device) => device == FlutterRunDevice.macos
            ? const LocalRunState(
                status: LocalRunStatus.running,
                readyForKeyCommands: true,
                log: '',
              )
            : LocalRunState.idle,
        source: source(guide != null),
        ongoingDeployRemaining: () => null,
        onDeploy: (_) {},
        onRun: (_) {},
        onStopRun: (_) {},
        onOpenOngoingDeploy: () {},
        onShowDeploys: () {},
      );

  Future<void> pump(
    WidgetTester tester, {
    required bool grouped,
    required double width,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: ETheme.material3Dark,
        home: Scaffold(
          body: WorkbenchTestList(
            entries: grouped
                ? const [group]
                : const [
                    SingleProjectEntry(finances),
                    SingleProjectEntry(workouts),
                  ],
            children: [
              const WorkbenchColumnHeaders(),
              if (grouped)
                WorkbenchRepoGroup(
                  repoGroup: group,
                  repoSource: source(false),
                  appRow: row,
                )
              else ...[
                row(finances),
                row(workouts),
              ],
            ],
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  }

  Finder cells(String project) => find.descendant(
    of: find.byKey(ValueKey(project)),
    matching: find.byType(WorkbenchRowCell),
  );

  Finder target(String project, String tooltip) => find.descendant(
    of: find.byKey(ValueKey(project)),
    matching: find.byWidgetPredicate(
      (w) => w is WorkbenchRowCell && w.tooltip.startsWith(tooltip),
    ),
  );

  testWidgets('target columns align with each header, including grouped apps', (
    tester,
  ) async {
    for (final grouped in [false, true]) {
      await pump(tester, grouped: grouped, width: 1300);
      for (final project in [finances, workouts]) {
        final id = project.projectId;
        final iphone = target(id, 'Deploy to iPhone');
        for (final (cell, header) in [
          (iphone, 'DEPLOY'),
          (target(id, 'Run on iPhone'), 'DEBUG RUN'),
          (target(id, grouped ? 'Diff' : 'Commit'), 'SOURCE'),
        ]) {
          expect(
            tester.getTopLeft(cell).dx + WorkbenchRowCell.contentInset,
            tester.getTopLeft(find.text(header)).dx,
          );
        }
        expect(
          tester.getCenter(iphone).dy,
          tester.getCenter(target(id, 'Run on iPhone')).dy,
        );
      }
      if (grouped) {
        expect(find.text('2 apps'), findsOneWidget);
        expect(find.text('Diff'), findsNWidgets(2));
        expect(
          tester.getTopLeft(find.text('Commit')).dx,
          tester.getTopLeft(find.text('Diff').first).dx,
        );
      }
      expect(
        tester.getSize(cells('finances').first),
        tester.getSize(cells('workouts').first),
      );
      expect(find.byTooltip('Running on Mac'), findsOneWidget);
      expect(target('workouts', 'Run on Mac'), findsNothing);
      expect(target('workouts', 'Deploy to Mac'), findsNothing);
      expect(
        tester.getSize(find.byKey(const ValueKey('workouts'))).height,
        lessThan(tester.getSize(find.byKey(const ValueKey('finances'))).height),
      );
      expect(
        find.descendant(
          of: target('finances', 'Deploy to iPhone'),
          matching: find.text('Changed'),
        ),
        findsOneWidget,
      );
      expect(
        tester
            .renderObjectList<RenderParagraph>(find.byType(RichText))
            .where((p) => p.didExceedMaxLines),
        isEmpty,
      );
    }
  });

  testWidgets(
    'narrow rows keep the same labels and put SOURCE directly above DEPLOY',
    (tester) async {
      await pump(tester, grouped: false, width: 320);
      for (final project in [finances, workouts]) {
        final id = project.projectId;
        final deploy = target(id, 'Deploy to iPhone');
        final run = target(id, 'Run on iPhone');
        final source = target(id, 'Commit');
        expect(tester.getTopLeft(source).dx, tester.getTopLeft(deploy).dx);
        expect(
          tester.getBottomLeft(source).dy,
          lessThan(tester.getTopLeft(deploy).dy),
        );
        expect(tester.getCenter(run).dy, tester.getCenter(deploy).dy);
        expect(tester.widget<WorkbenchRowCell>(deploy).title, isNull);
      }
    },
  );

  testWidgets('a wide row reads Source, Deploy, Debug run', (tester) async {
    await pump(tester, grouped: false, width: 1400);
    final id = finances.projectId;
    final List<double> leftEdges = [
      for (final action in ['Commit', 'Deploy to iPhone', 'Run on iPhone'])
        tester.getTopLeft(target(id, action)).dx,
    ];
    expect(leftEdges, orderedEquals([...leftEdges]..sort()));
    expect(leftEdges.toSet(), hasLength(3));
  });

  Future<void> pumpBackedUp(
    WidgetTester tester,
    SyncDatabaseBackup? syncDatabaseBackup,
  ) async {
    final project = WorkbenchProject(
      projectId: 'health',
      name: 'health',
      path: '/tmp/health',
      platforms: const {DeployPlatform.ios},
      syncDatabaseBackup: syncDatabaseBackup,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ETheme.material3Dark,
        home: Scaffold(
          body: WorkbenchTestList(
            entries: [SingleProjectEntry(project)],
            children: [row(project)],
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  }

  final redRow = find.byWidgetPredicate(
    (widget) =>
        widget is DecoratedBox &&
        widget.decoration is BoxDecoration &&
        (widget.decoration as BoxDecoration).color == EColors.dangerSoft,
  );

  SyncDatabaseBackup backedUp(Duration ago) => SyncDatabaseBackup(
    databaseName: 'health',
    lastBackupAt: clock.now().subtract(ago),
  );

  testWidgets(
    'a row is red with a reason when the newest is over 40 hours old',
    (tester) async {
      await pumpBackedUp(
        tester,
        backedUp(const Duration(hours: 40, minutes: 1)),
      );
      expect(redRow, findsOneWidget);
      expect(find.text('No backup in 1d'), findsOneWidget);
    },
  );

  testWidgets('a row is red with a reason when there is none', (tester) async {
    await pumpBackedUp(
      tester,
      const SyncDatabaseBackup(databaseName: 'health'),
    );
    expect(redRow, findsOneWidget);
    expect(find.text('No backup'), findsOneWidget);
  });

  testWidgets(
    'a row shows nothing about backups when backed up within 40 hours',
    (tester) async {
      await pumpBackedUp(
        tester,
        backedUp(const Duration(hours: 39, minutes: 59)),
      );
      expect(redRow, findsNothing);
      expect(find.textContaining('backup'), findsNothing);
      expect(find.textContaining('1d'), findsNothing);
    },
  );

  testWidgets(
    'a row shows nothing about backups when the project has no database',
    (tester) async {
      await pumpBackedUp(tester, null);
      expect(redRow, findsNothing);
      expect(find.textContaining('backup'), findsNothing);
    },
  );
}
