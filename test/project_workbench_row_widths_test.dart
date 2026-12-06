import 'package:ethan_ui/ethan_ui.dart';
import 'package:workbench/commit/uncommitted_change_counts.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/projects/project_workbench_row.dart';
import 'package:workbench/projects/workbench_row_source_column.dart';
import 'package:workbench/projects/workbench_project.dart';
import 'package:workbench/projects/workbench_row_detail.dart';
import 'package:workbench/projects/workbench_row_layout.dart';
import 'package:workbench/run/flutter_run_device.dart';
import 'package:workbench/run/flutter_run_exception.dart';
import 'package:workbench/run/local_run_state.dart';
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
    projectId: 'workbench',
    name: 'workbench',
    path: '/tmp/workbench',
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
    projectId: 'health',
    name: 'health',
    path: '/tmp/health',
    platforms: const {DeployPlatform.ios},
    lastDeployedAt: {
      DeployPlatform.ios: DateTime.now().subtract(const Duration(days: 1)),
    },
    sourceStatus: const {DeployPlatform.ios: DeploySourceStatus.changed},
  );

  Widget row(
    WorkbenchProject project, {
    UncommittedChangeCounts? counts,
    LocalRunState Function(FlutterRunDevice device)? runStateFor,
    DeployJob? ongoingDeploy,
    List<DeployJob> waitingDeploys = const [],
  }) => ProjectWorkbenchRow(
    project: project,
    columns: columns,
    platforms: columns.platforms,
    runStateFor: runStateFor ?? (_) => LocalRunState.idle,
    ongoingDeploy: ongoingDeploy,
    waitingDeploys: waitingDeploys,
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

  DeployJob deployJob(DeployPlatform platform, DeployJobStatus status) =>
      DeployJob(
        jobId: '${platform.name}-${status.name}',
        projectId: changedBoth.projectId,
        projectName: changedBoth.name,
        platform: platform,
        force: false,
        status: status,
        log: '',
        createdAt: DateTime(2026),
      );

  /// Renders [rows] at the boundary of every level of detail (its
  /// narrowest width) at the meSim text size, and fails on any line of row
  /// text that does not fit. Each level is tested compact or not, whichever
  /// the window at its boundary is.
  Future<void> expectNoRowTextTruncatesAtAnyLevel(
    WidgetTester tester,
    List<Widget> rows,
  ) async {
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final double textScale = _meSimTextScaler.scale(1);
    final Set<WorkbenchRowDetails> levelsTested = {};
    for (final bool compact in [false, true]) {
      for (final WorkbenchRowDetails details in WorkbenchRowDetails.narrowing) {
        final double rowPadH = compact
            ? WorkbenchRowLayout.compactRowPadH
            : WorkbenchRowLayout.rowPadH;
        final double windowWidth =
            columns.rowWidthShowing(
              details,
              compact: compact,
              textScale: textScale,
            ) +
            rowPadH * 2;
        tester.view.physicalSize = Size(windowWidth, 900) * 3;
        await tester.pumpWidget(
          MaterialApp(
            theme: ETheme.material3Dark,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: _meSimTextScaler),
              child: child!,
            ),
            home: Scaffold(body: Column(children: rows)),
          ),
        );
        final WorkbenchRowDetails shown = tester
            .widget<WorkbenchRowDetailsScope>(
              find.byType(WorkbenchRowDetailsScope).first,
            )
            .details;
        // At this width the screen is the other width class.
        if (shown != details) continue;
        levelsTested.add(details);
        expect(tester.takeException(), isNull, reason: '$details');
        final List<String> truncated = [
          for (final RenderParagraph paragraph in tester.renderObjectList(
            find.byType(RichText),
          ))
            if (paragraph.didExceedMaxLines) paragraph.text.toPlainText(),
        ];
        expect(truncated, isEmpty, reason: '$details');
      }
    }
    expect(levelsTested, WorkbenchRowDetails.narrowing.toSet());
  }

  testWidgets('no row text truncates at any level of detail', (tester) async {
    await expectNoRowTextTruncatesAtAnyLevel(tester, [
      row(
        changedBoth,
        counts: const UncommittedChangeCounts(
          added: 758,
          removed: 2104,
          isClean: false,
        ),
      ),
      row(iosOnlyChanged),
    ]);
  });

  testWidgets('no status word truncates at any level of detail', (
    tester,
  ) async {
    final Map<FlutterRunDevice, LocalRunState> runStates = {
      FlutterRunDevice.meSim: const LocalRunState(
        status: LocalRunStatus.starting,
        log: '',
        readyForKeyCommands: false,
      ),
      FlutterRunDevice.iphone: const LocalRunState(
        status: LocalRunStatus.stopping,
        log: '',
        readyForKeyCommands: false,
      ),
      FlutterRunDevice.macos: const LocalRunState(
        status: LocalRunStatus.running,
        log: '',
        readyForKeyCommands: true,
        flutterException: FlutterRunException(),
      ),
    };
    // `11mo ago` is the widest age; beside it sits the widest word that can
    // follow an age (`Changed`).
    final deployedElevenMonthsAgo = WorkbenchProject(
      projectId: 'books',
      name: 'books',
      path: '/tmp/books',
      platforms: const {DeployPlatform.macos, DeployPlatform.ios},
      lastDeployedAt: {
        for (final DeployPlatform platform in DeployPlatform.values)
          platform: DateTime.now().subtract(const Duration(days: 330)),
      },
      sourceStatus: const {
        DeployPlatform.ios: DeploySourceStatus.changed,
        DeployPlatform.macos: DeploySourceStatus.changed,
      },
    );
    final List<Widget> rows = [
      for (final DeployJobStatus status in DeployJobStatus.values)
        if (!status.isTerminal)
          row(
            deployedElevenMonthsAgo,
            runStateFor: (device) => runStates[device]!,
            ongoingDeploy: deployJob(DeployPlatform.ios, status),
          ),
      row(
        deployedElevenMonthsAgo,
        waitingDeploys: [
          deployJob(DeployPlatform.macos, DeployJobStatus.waiting),
        ],
      ),
    ];

    tester.view.physicalSize = const Size(1600, 900) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: Column(children: rows)),
      ),
    );
    for (final String statusWord in [
      'Waiting',
      'Queued',
      'Running',
      '11mo ago',
      'Changed',
    ]) {
      expect(
        find.textContaining(statusWord, findRichText: true),
        findsWidgets,
        reason: '$statusWord is not on screen to measure',
      );
    }

    await expectNoRowTextTruncatesAtAnyLevel(tester, rows);
  });
}
