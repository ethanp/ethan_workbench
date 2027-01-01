import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:workbench/commit/uncommitted_change_counts.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/projects/project_workbench_row.dart';
import 'package:workbench/projects/workbench_row_source_column.dart';
import 'package:workbench/projects/workbench_project.dart';
import 'package:workbench/projects/workbench_row_detail.dart';
import 'package:workbench/projects/workbench_row_layout.dart';
import 'package:workbench/projects/workbench_row_columns.dart';
import 'package:workbench/projects/workbench_row_cell.dart';
import 'package:workbench/projects/project_list_entry.dart';
import 'package:workbench/backups/sync_database_backup.dart';

import 'support/workbench_test_list.dart';

import 'package:workbench/run/flutter_run_device.dart';
import 'package:workbench/run/flutter_run_exception.dart';
import 'package:workbench/run/local_run_state.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The text size the meSim simulator is set to.
const _meSimTextScaler = TextScaler.linear(1.235);

void main() {
  setUpAll(ETheme.loadAssetsForWidgetTests);

  final changedBoth = WorkbenchProject(
    projectId: 'workbench',
    name: 'workbench',
    path: '/tmp/workbench',
    platforms: const {DeployPlatform.macos, DeployPlatform.ios},
    lastDeployedAt: {
      DeployPlatform.ios: screenshotMoment.subtract(const Duration(hours: 4)),
      DeployPlatform.macos: screenshotMoment.subtract(const Duration(days: 1)),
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
      DeployPlatform.ios: screenshotMoment.subtract(const Duration(days: 1)),
    },
    sourceStatus: const {DeployPlatform.ios: DeploySourceStatus.changed},
  );

  Widget row(
    WorkbenchProject project, {
    UncommittedChangeCounts? counts,
    LocalRunState Function(FlutterRunDevice device)? runStateFor,
    DeployJob? ongoingDeploy,
    Duration? ongoingDeployRemaining,
    List<DeployJob> waitingDeploys = const [],
  }) => ProjectWorkbenchRow(
    project: project,
    platforms: WorkbenchTestList.platforms,
    runStateFor: runStateFor ?? (_) => LocalRunState.idle,
    ongoingDeploy: ongoingDeploy,
    ongoingDeployRemaining: () => ongoingDeployRemaining,
    waitingDeploys: waitingDeploys,
    source: WorkbenchRowSourceColumn(
      lineAgeSubtitle: '26.1k',
      onLineAge: () {},
      changesScope: WorkbenchSourceChangesScope.repo,
      changes: counts ?? UncommittedChangeCounts.clean,
      onChangesSelected: () {},
    ),
    onDeploy: (_) {},
    onRun: (_) {},
    onStopRun: (_) {},
    onOpenOngoingDeploy: () {},
    onShowDeploys: () {},
  );

  DeployJob deployJob(
    DeployPlatform platform,
    DeployJobStatus status, {
    String projectId = 'books',
  }) => DeployJob(
    jobId: '${platform.name}-${status.name}',
    projectId: projectId,
    projectName: projectId,
    platform: platform,
    force: false,
    status: status,
    log: '',
    createdAt: DateTime(2026),
  );

  /// Renders [rows] at the meSim text size at every window width from the
  /// fullest layout's down to the narrowest's, and fails on any line of row
  /// text that does not fit at whichever level of detail that width gets.
  /// Returns the levels of detail those widths reached.
  Future<Set<WorkbenchRowDetails>> expectNoRowTextTruncatesAtAnyLevel(
    WidgetTester tester,
    List<Widget> rows,
  ) async {
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final entries = [
      for (final row in rows.cast<ProjectWorkbenchRow>())
        SingleProjectEntry(row.project),
    ];
    final columns = WorkbenchRowColumns(
      platforms: WorkbenchTestList.platforms,
      canRunLocally: true,
      entries: entries,
    );
    final Set<WorkbenchRowDetails> levelsTested = {};
    final List<double> windowWidths = [
      for (final candidate in columns.layouts(_meSimTextScaler))
        candidate.contentWidth +
            WorkbenchRowLayout.listChromeWidth(compact: false),
    ]..sort();
    for (
      var windowWidth = windowWidths.last;
      windowWidth >= windowWidths.first;
      windowWidth -= 3
    ) {
      tester.view.physicalSize = Size(windowWidth, 3000) * 3;
      await tester.pumpWidget(
        MaterialApp(
          theme: ETheme.material3Dark,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: _meSimTextScaler),
            child: child!,
          ),
          home: Scaffold(
            body: WorkbenchTestList(entries: entries, children: rows),
          ),
        ),
      );
      final details = tester
          .widget<WorkbenchRowLayoutScope>(find.byType(WorkbenchRowLayoutScope))
          .layout
          .details;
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
    return levelsTested;
  }

  testWidgetsAtScreenshotMoment(
    'deploy, run and change counts keep the same cell bounds',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final width in [1500.0, 700.0, 430.0, 320.0]) {
        await tester.binding.setSurfaceSize(Size(width, 900));
        List<Rect>? idle;
        for (final active in [false, true, false]) {
          final project = WorkbenchProject(
            projectId: changedBoth.projectId,
            path: changedBoth.path,
            name: changedBoth.name,
            platforms: changedBoth.platforms,
            sourceStatus: changedBoth.sourceStatus,
            lastDeployedAt: {
              DeployPlatform.ios: screenshotMoment.subtract(
                active ? const Duration(days: 330) : const Duration(hours: 2),
              ),
            },
          );
          await tester.pumpWidget(
            MaterialApp(
              theme: ETheme.material3Dark,
              home: Scaffold(
                body: WorkbenchTestList(
                  entries: [
                    SingleProjectEntry(project),
                    SingleProjectEntry(iosOnlyChanged),
                  ],
                  children: [
                    row(
                      project,
                      counts: active
                          ? const UncommittedChangeCounts(
                              added: 88800,
                              removed: 88800,
                              isClean: false,
                            )
                          : UncommittedChangeCounts.clean,
                      runStateFor: (_) => active
                          ? const LocalRunState(
                              status: LocalRunStatus.running,
                              log: '',
                              readyForKeyCommands: true,
                            )
                          : LocalRunState.idle,
                      ongoingDeploy: active
                          ? deployJob(
                              DeployPlatform.ios,
                              DeployJobStatus.running,
                              projectId: project.projectId,
                            )
                          : null,
                      ongoingDeployRemaining: const Duration(
                        hours: 1,
                        minutes: 58,
                      ),
                    ),
                    row(iosOnlyChanged),
                  ],
                ),
              ),
            ),
          );
          final bounds = [
            for (final box in tester.renderObjectList<RenderBox>(
              find.byType(WorkbenchRowCell),
            ))
              box.localToGlobal(Offset.zero) & box.size,
          ];
          idle ??= bounds;
          expect(bounds, idle);
          expect(
            find.byTooltip('Stop run'),
            active ? findsWidgets : findsNothing,
          );
          expect(tester.takeException(), isNull);
        }
      }
    },
  );

  testWidgetsAtScreenshotMoment(
    'an overdue backup is never cut off beside a long name',
    (tester) async {
      await expectNoRowTextTruncatesAtAnyLevel(tester, [
        for (final Duration? backupAgo in const [Duration(days: 330), null])
          row(
            WorkbenchProject(
              projectId: 'long',
              name: 'a_project_with_a_long_name',
              path: '/tmp/long',
              platforms: const {DeployPlatform.ios},
              syncDatabaseBackup: SyncDatabaseBackup(
                databaseName: 'long',
                lastBackupAt: backupAgo == null
                    ? null
                    : screenshotMoment.subtract(backupAgo),
              ),
            ),
          ),
      ]);
    },
  );

  testWidgetsAtScreenshotMoment(
    'no row text truncates at any level of detail',
    (tester) async {
      final levelsReached = await expectNoRowTextTruncatesAtAnyLevel(tester, [
        row(
          changedBoth,
          counts: const UncommittedChangeCounts(
            added: 88800,
            removed: 88800,
            isClean: false,
          ),
        ),
        row(iosOnlyChanged),
      ]);
      expect(levelsReached.length, greaterThan(1));
    },
  );

  testWidgetsAtScreenshotMoment(
    'no status word truncates at any level of detail',
    (tester) async {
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
      // `11mo ago` and `~58m left` are the widest ages; beside them sit the
      // widest words that can follow one (`Changed`, `Running`).
      final deployedElevenMonthsAgo = WorkbenchProject(
        projectId: 'books',
        name: 'books',
        path: '/tmp/books',
        platforms: const {DeployPlatform.macos, DeployPlatform.ios},
        lastDeployedAt: {
          for (final DeployPlatform platform in DeployPlatform.values)
            platform: screenshotMoment.subtract(const Duration(days: 330)),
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
              ongoingDeployRemaining: const Duration(minutes: 57, seconds: 1),
            ),
        row(
          deployedElevenMonthsAgo,
          ongoingDeploy: deployJob(DeployPlatform.ios, DeployJobStatus.running),
          ongoingDeployRemaining: const Duration(hours: 23, minutes: 59),
        ),
        row(
          deployedElevenMonthsAgo,
          ongoingDeploy: deployJob(DeployPlatform.ios, DeployJobStatus.running),
          ongoingDeployRemaining: Duration.zero,
        ),
        row(
          deployedElevenMonthsAgo,
          waitingDeploys: [
            deployJob(DeployPlatform.macos, DeployJobStatus.waiting),
          ],
        ),
      ];

      tester.view.physicalSize = const Size(1600, 1800) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WorkbenchTestList(
              entries: [SingleProjectEntry(deployedElevenMonthsAgo)],
              children: rows,
            ),
          ),
        ),
      );
      for (final String statusWord in [
        'Waiting',
        'Queued',
        'Running',
        '11mo ago',
        '~58m left',
        '~23h 59m left',
        'Overdue',
        'Changed',
      ]) {
        expect(
          find.textContaining(statusWord, findRichText: true),
          findsWidgets,
          reason: '$statusWord is not on screen to measure',
        );
      }

      final levelsReached = await expectNoRowTextTruncatesAtAnyLevel(
        tester,
        rows,
      );
      expect(levelsReached.length, greaterThan(1));
    },
  );
}
