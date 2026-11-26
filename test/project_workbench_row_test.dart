import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_workbench/deploy/deploy_platform.dart';
import 'package:ethan_workbench/commit/uncommitted_change_counts.dart';
import 'package:ethan_workbench/projects/workbench_repo_group.dart';
import 'package:ethan_workbench/projects/project_workbench_row.dart';
import 'package:ethan_workbench/projects/workbench_column_headers.dart';
import 'package:ethan_workbench/projects/workbench_project.dart';
import 'package:ethan_workbench/projects/workbench_row_deploy_column.dart';
import 'package:ethan_workbench/projects/workbench_row_layout.dart';
import 'package:ethan_workbench/projects/workbench_row_run_column.dart';
import 'package:ethan_workbench/projects/workbench_row_source_column.dart';
import 'package:ethan_workbench/run/local_run_state.dart';
import 'package:ethan_workbench/run/flutter_run_device.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(ETheme.loadFontsForWidgetTests);
  const columns = WorkbenchRowColumns(
    platforms: [DeployPlatform.ios, DeployPlatform.macos],
    canRunLocally: true,
    showSource: true,
  );
  const changedOnIos = WorkbenchProject(
    projectId: 'spend_trends',
    name: 'spend_trends',
    path: '/tmp/spend_trends',
    platforms: {DeployPlatform.macos, DeployPlatform.ios},
    sourceStatus: {DeployPlatform.ios: DeploySourceStatus.changed},
  );
  const iosOnly = WorkbenchProject(
    projectId: 'workouts',
    name: 'workouts',
    path: '/tmp/workouts',
    platforms: {DeployPlatform.ios},
  );

  Widget row(WorkbenchProject project) => ProjectWorkbenchRow(
    key: ValueKey(project.projectId),
    project: project,
    columns: columns,
    platforms: columns.platforms,
    runStateFor: (_) => LocalRunState.idle,
    source: const WorkbenchRowSourceColumn(
      showLineAge: true,
      lineAgeSubtitle: '…',
      onLineAge: _noop,
      showCommit: true,
      uncommittedChanges: null,
      onCommit: null,
    ),
    onDeploy: (_) {},
    onRun: (_) {},
    onStopRun: (_) {},
    onOpenOngoingDeploy: () {},
  );

  Future<void> pumpList(WidgetTester tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(1300, 600));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              const WorkbenchColumnHeaders(columns: columns),
              row(changedOnIos),
              row(iosOnly),
            ],
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  }

  Finder inRow(String projectId, Finder matching) =>
      find.descendant(of: find.byKey(ValueKey(projectId)), matching: matching);

  testWidgets('every row is the same height', (tester) async {
    await pumpList(tester);
    expect(
      tester.getSize(find.byKey(const ValueKey('spend_trends'))).height,
      tester.getSize(find.byKey(const ValueKey('workouts'))).height,
    );
  });

  testWidgets('each header sits over its column in every row', (tester) async {
    await pumpList(tester);
    for (final (String header, Type column) in [
      ('DEBUG RUN', WorkbenchRowRunColumn),
      ('DEPLOY', WorkbenchRowDeployColumn),
      ('SOURCE', WorkbenchRowSourceColumn),
    ]) {
      final double headerLeft = tester.getTopLeft(find.text(header)).dx;
      for (final projectId in ['spend_trends', 'workouts']) {
        final double columnLeft = tester
            .getTopLeft(inRow(projectId, find.byType(column)))
            .dx;
        expect(headerLeft - columnLeft, closeTo(8, 1), reason: header);
      }
    }
  });

  testWidgets('changed shows inside the iPhone deploy line', (tester) async {
    await pumpList(tester);
    final Finder deployColumn = inRow(
      'spend_trends',
      find.byType(WorkbenchRowDeployColumn),
    );
    final Rect iphoneLine = tester.getRect(
      find.descendant(
        of: deployColumn,
        matching: find.byIcon(Icons.phone_iphone_rounded),
      ),
    );
    final Rect changedChip = tester.getRect(
      find.descendant(of: deployColumn, matching: find.text('Changed')),
    );
    expect(tester.getRect(deployColumn).contains(changedChip.center), isTrue);
    expect(changedChip.center.dy, closeTo(iphoneLine.center.dy, 2));
  });

  testWidgets('an unsupported platform keeps a disabled placeholder', (
    tester,
  ) async {
    await pumpList(tester);
    expect(
      find.descendant(
        of: inRow('workouts', find.byType(WorkbenchRowDeployColumn)),
        matching: find.byTooltip('Mac · No macOS target'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: inRow('workouts', find.byType(WorkbenchRowRunColumn)),
        matching: find.textContaining('Mac'),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'no row text truncates on the Mac: long name, live run, missing target',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(1300, 600));
      const runningOnMac = WorkbenchProject(
        projectId: 'ethan_workbench',
        name: 'ethan_workbench',
        path: '/tmp/ethan_workbench',
        platforms: {DeployPlatform.macos, DeployPlatform.ios},
      );
      const macRunning = LocalRunState(
        status: LocalRunStatus.running,
        log: '',
        readyForKeyCommands: true,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                ProjectWorkbenchRow(
                  key: const ValueKey('ethan_workbench'),
                  project: runningOnMac,
                  columns: columns,
                  platforms: columns.platforms,
                  runStateFor: (device) => device == FlutterRunDevice.macos
                      ? macRunning
                      : LocalRunState.idle,
                  source: const WorkbenchRowSourceColumn(
                    showLineAge: true,
                    lineAgeSubtitle: '…',
                    onLineAge: _noop,
                    showCommit: true,
                    uncommittedChanges: null,
                    onCommit: null,
                  ),
                  onDeploy: (_) {},
                  onRun: (_) {},
                  onStopRun: (_) {},
                  onOpenOngoingDeploy: () {},
                ),
                row(iosOnly),
              ],
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);

      final List<String> truncated = [
        for (final RenderParagraph paragraph in tester.renderObjectList(
          find.descendant(
            of: find.byType(ProjectWorkbenchRow),
            matching: find.byType(RichText),
          ),
        ))
          if (paragraph.didExceedMaxLines) paragraph.text.toPlainText(),
      ];
      expect(truncated, isEmpty);
      expect(
        find.descendant(
          of: inRow('ethan_workbench', find.byType(WorkbenchRowRunColumn)),
          matching: find.text('Running'),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('a repo group keeps every column under its header', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(1300, 600));
    Widget appRow(WorkbenchProject project, int appIndex) =>
        ProjectWorkbenchRow(
          key: ValueKey(project.projectId),
          project: project,
          columns: columns,
          platforms: columns.platforms,
          runStateFor: (_) => LocalRunState.idle,
          borderRadius: WorkbenchRepoGroup.appRowRadius(appIndex, appCount: 2),
          source: WorkbenchRowFolderDiffColumn(
            folderChanges: const UncommittedChangeCounts(
              added: 12,
              removed: 3,
              isClean: false,
            ),
            onShowFolderDiff: () {},
          ),
          onDeploy: (_) {},
          onRun: (_) {},
          onStopRun: (_) {},
          onOpenOngoingDeploy: () {},
        );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              const WorkbenchColumnHeaders(columns: columns),
              WorkbenchRepoGroup(
                columns: columns,
                repoName: 'monorepo',
                repoSource: const WorkbenchRowSourceColumn(
                  showLineAge: true,
                  lineAgeSubtitle: '40k',
                  onLineAge: _noop,
                  showCommit: true,
                  uncommittedChanges: UncommittedChangeCounts(
                    added: 20,
                    removed: 5,
                    isClean: false,
                  ),
                  onCommit: _noop,
                ),
                appRows: [appRow(changedOnIos, 0), appRow(iosOnly, 1)],
              ),
            ],
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);

    final double sourceHeaderLeft = tester.getTopLeft(find.text('SOURCE')).dx;
    expect(
      sourceHeaderLeft -
          tester.getTopLeft(find.byType(WorkbenchRowSourceColumn)).dx,
      closeTo(8, 1),
    );
    for (final projectId in ['spend_trends', 'workouts']) {
      expect(
        sourceHeaderLeft -
            tester
                .getTopLeft(
                  inRow(projectId, find.byType(WorkbenchRowFolderDiffColumn)),
                )
                .dx,
        closeTo(8, 1),
      );
    }
    expect(find.text('2 apps'), findsOneWidget);
    expect(find.byType(WorkbenchRowFolderDiffColumn), findsNWidgets(2));
    expect(find.byType(WorkbenchRowSourceColumn), findsOneWidget);
  });
}

void _noop() {}
