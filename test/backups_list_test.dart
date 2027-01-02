import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/backups/backup_report.dart';
import 'package:workbench/backups/database_restore_check.dart';
import 'package:workbench/backups/postgres_dump.dart';
import 'package:workbench/backups/sync_database_backup.dart';
import 'package:workbench/projects/projects_screen.dart';

import 'support/projects_screen_sample.dart';

/// Backups in the Actions project list, on the phone and on the Mac.
void main() {
  setUpAll(
    autoUpdateGoldenFiles
        ? ETheme.loadAssetsForWidgetTests
        : ETheme.loadFontsForWidgetTests,
  );

  final DateTime now = screenshotMoment;
  final DateTime lastRoundAt = now.subtract(const Duration(hours: 9));
  final DateTime restoreCheckAt = now.subtract(const Duration(days: 3));

  AppBackup app(
    String databaseName,
    List<DumpedTable> tables, {
    Duration ago = const Duration(hours: 9),
    List<String> dumpRunProblems = const [],
    String restoreCheckOutcome = 'ok',
  }) => AppBackup(
    database: SyncDatabaseBackup(
      databaseName: databaseName,
      lastBackupAt: now.subtract(ago),
      dumpRunProblems: dumpRunProblems,
      restoreCheck: DatabaseRestoreCheck(
        checkedAt: restoreCheckAt,
        outcome: restoreCheckOutcome,
      ),
    ),
    tables: tables,
  );

  const booksTables = [
    DumpedTable(name: 'books', rowCount: 142, byteCount: 6154068),
    DumpedTable(name: 'progress_events', rowCount: 912, byteCount: 61928),
  ];

  /// Sizes like the real ones, with [books] in whatever state a test needs.
  BackupReport fleetReport({required AppBackup books}) => BackupReport(
    lastRoundAt: lastRoundAt,
    lastCopiedAt: now.subtract(const Duration(minutes: 22)),
    lastRestoreCheckAt: restoreCheckAt,
    apps: [
      books,
      app('finances', const [
        DumpedTable(
          name: 'account_balance_snapshots',
          rowCount: 29288,
          byteCount: 3132292,
        ),
        DumpedTable(name: 'transactions', rowCount: 10105, byteCount: 3113685),
        DumpedTable(name: 'sync_state', rowCount: 0, byteCount: 0),
      ]),
      app('health', const [
        DumpedTable(name: 'health_notes', rowCount: 1472, byteCount: 521387),
        DumpedTable(name: 'check_ins', rowCount: 1347, byteCount: 208635),
      ]),
      app('stocks', const [
        DumpedTable(name: 'comparison_views', rowCount: 0, byteCount: 0),
      ]),
      app('weather', const [
        DumpedTable(name: 'saved_cities', rowCount: 30, byteCount: 3741),
      ]),
      app('workouts', const [
        DumpedTable(
          name: 'cardio_route_points',
          rowCount: 77447,
          byteCount: 17907304,
        ),
        DumpedTable(
          name: 'heart_rate_samples',
          rowCount: 780,
          byteCount: 136915,
        ),
        DumpedTable(name: 'cardio_workouts', rowCount: 247, byteCount: 110132),
        DumpedTable(name: 'exercises', rowCount: 141, byteCount: 41009),
        DumpedTable(name: 'session_set_logs', rowCount: 187, byteCount: 24679),
        DumpedTable(name: 'workout_templates', rowCount: 8, byteCount: 3458),
        DumpedTable(name: 'todays_workout', rowCount: 1, byteCount: 528),
        DumpedTable(name: 'body_check_ins', rowCount: 0, byteCount: 0),
        DumpedTable(name: 'cardio_distance_samples', rowCount: 0, byteCount: 0),
        DumpedTable(name: 'cardio_step_samples', rowCount: 0, byteCount: 0),
        DumpedTable(name: 'session_notes', rowCount: 0, byteCount: 0),
      ]),
    ],
  );

  final BackupReport goodReport = fleetReport(books: app('books', booksTables));
  final BackupReport reportWithProblems = fleetReport(
    books: app(
      'books',
      booksTables,
      ago: const Duration(days: 2, hours: 9),
      dumpRunProblems: ['books: dump failed'],
      restoreCheckOutcome: 'missing or short tables',
    ),
  );

  late SampleCheckouts checkouts;

  Future<List<int>> openBackups(
    WidgetTester tester, {
    required EScreenFixture screen,
    required BackupReport report,
  }) async {
    screen.apply(tester);
    checkouts = (await tester.runAsync(SampleCheckouts.create))!;
    addTearDown(checkouts.delete);
    final problemCounts = <int>[];
    final StubLocalRunRegistry registry = StubLocalRunRegistry([]);
    addTearDown(registry.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: ETheme.material3Dark,
        debugShowCheckedModeBanner: false,
        home: ProjectsScreen(
          localRunRegistry: registry,
          trigger: sampleDeployTrigger(
            checkouts.projects,
            onPhone: screen == EScreenFixture.ethansIphone,
            backupReport: report,
          ),
          onBackupProblemCountChanged: problemCounts.add,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await checkouts.precacheIcons(tester);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    return problemCounts;
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Finder cell(String tooltipStart) => find.byWidgetPredicate(
    (widget) =>
        widget is Tooltip &&
        (widget.message?.startsWith(tooltipStart) ?? false),
  );

  void expectNoTextCutOff(WidgetTester tester) {
    expect(tester.takeException(), isNull);
    expect([
      for (final RenderParagraph paragraph in tester.renderObjectList(
        find.byType(RichText),
      ))
        if (paragraph.didExceedMaxLines) paragraph.text.toPlainText(),
    ], isEmpty);
  }

  /// Written with `--update-goldens` and never compared. Drawing it again at
  /// another time gives the same pixels.
  Future<void> updateScreenshot(WidgetTester tester, String name) async {
    if (!autoUpdateGoldenFiles) return;
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../screenshots/$name.png'),
    );
  }

  testWidgetsAtScreenshotMoment(
    'the phone lists backups third, a row per database, and a '
    'cell opens its tables',
    (tester) async {
      final List<int> problemCounts = await openBackups(
        tester,
        screen: EScreenFixture.ethansIphone,
        report: goodReport,
      );
      final List<double> segmentLefts = [
        for (final verb in ['Source', 'Deploy', 'Backups', 'Run'])
          tester.getTopLeft(find.text(verb).last).dx,
      ];
      expect(segmentLefts, [...segmentLefts]..sort());

      await tester.tap(find.text('Backups').last);
      await settle(tester);
      for (final app in goodReport.apps) {
        expect(cell('Last backup of ${app.database.databaseName}'), findsOne);
        expect(cell('Backup size of ${app.database.databaseName}'), findsOne);
      }
      expect(find.text('LAST'), findsOneWidget);
      expect(find.text('SIZE'), findsOneWidget);
      expect(find.text('No backup problems'), findsOneWidget);
      expect(problemCounts, isEmpty);
      expectNoTextCutOff(tester);
      await updateScreenshot(tester, 'backups-iphone14promax');

      await tester.tap(cell('Last backup of finances'));
      await settle(tester);
      expect(find.text('10,105'), findsOneWidget);
      expect(find.text('Empty: sync_state'), findsOneWidget);
      expectNoTextCutOff(tester);
      await updateScreenshot(tester, 'backups-tables-iphone14promax');
    },
  );

  testWidgetsAtScreenshotMoment(
    'problems turn their row red, lead the list and are counted',
    (tester) async {
      final List<int> problemCounts = await openBackups(
        tester,
        screen: EScreenFixture.ethansIphone,
        report: reportWithProblems,
      );
      await tester.tap(find.text('Backups').last);
      await settle(tester);
      expect(find.text('2 backup problems'), findsOneWidget);
      expect(find.text('Last backup failed'), findsOneWidget);
      expect(problemCounts, [2]);
      expectNoTextCutOff(tester);
      await updateScreenshot(tester, 'backups-problems-iphone14promax');

      await tester.tap(find.text('2 backup problems'));
      await settle(tester);
      // Its icons are decoded at a size of their own.
      await checkouts.precacheIcons(tester);
      expect(
        find.text('5 of 6 apps backed up in the last round'),
        findsOneWidget,
      );
      expect(find.text('1 failed'), findsOneWidget);
      expectNoTextCutOff(tester);
      await updateScreenshot(tester, 'backups-status-iphone14promax');
    },
  );

  for (final (String name, double width) in [
    ('backups-mac', 1440),
    ('backups-mac-middle', 900),
    ('backups-mac-narrow', 620),
  ]) {
    testWidgetsAtScreenshotMoment(
      'a ${width.round()} wide Mac window shows backups',
      (tester) async {
        await openBackups(
          tester,
          screen: EScreenFixture.macWindow(width: width, height: 900),
          report: reportWithProblems,
        );
        if (width < 700) {
          await tester.tap(find.text('Backups').last);
          await settle(tester);
        } else {
          expect(find.text('BACKUPS'), findsOneWidget);
          expect(cell('Last backup of books'), findsOne);
        }
        expectNoTextCutOff(tester);
        // Only the full-width window is pictured in the product guide.
        if (width == 1440) await updateScreenshot(tester, name);
      },
    );
  }
}
