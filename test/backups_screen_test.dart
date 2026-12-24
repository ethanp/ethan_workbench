import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/backups/backup_report.dart';
import 'package:workbench/backups/backups_screen.dart';
import 'package:workbench/backups/database_restore_check.dart';
import 'package:workbench/backups/postgres_dump.dart';
import 'package:workbench/backups/sync_database_backup.dart';

import 'support/projects_screen_sample.dart';

/// The Backups tab on the phone and on the Mac.
void main() {
  setUpAll(ETheme.loadAssetsForWidgetTests);

  final DateTime now = DateTime.now();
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

  Future<List<int>> openBackups(
    WidgetTester tester, {
    required EScreenFixture screen,
    required BackupReport report,
  }) async {
    screen.apply(tester);
    final SampleCheckouts checkouts = (await tester.runAsync(
      SampleCheckouts.create,
    ))!;
    addTearDown(checkouts.delete);
    final problemCounts = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: ETheme.material3Dark,
        debugShowCheckedModeBanner: false,
        home: BackupsScreen(
          trigger: sampleDeployTrigger(
            checkouts.projects,
            backupReport: report,
          ),
          onProblemCountChanged: problemCounts.add,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await checkouts.precacheIcons(tester);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    return problemCounts;
  }

  void expectNoTextCutOff(WidgetTester tester) {
    expect(tester.takeException(), isNull);
    expect([
      for (final RenderParagraph paragraph in tester.renderObjectList(
        find.byType(RichText),
      ))
        if (paragraph.didExceedMaxLines) paragraph.text.toPlainText(),
    ], isEmpty);
  }

  /// Times change by the hour, so a picture is written with
  /// `--update-goldens` and never compared.
  Future<void> updateScreenshot(WidgetTester tester, String name) async {
    if (!autoUpdateGoldenFiles) return;
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../screenshots/$name.png'),
    );
  }

  testWidgets('the phone answers all three questions, and an app opens to '
      'its tables', (tester) async {
    final List<int> problemCounts = await openBackups(
      tester,
      screen: EScreenFixture.ethansIphone,
      report: goodReport,
    );
    expect(find.text('No backup problems'), findsOneWidget);
    expect(
      find.text('6 of 6 apps backed up in the last round'),
      findsOneWidget,
    );
    expect(find.text('9h ago'), findsOneWidget);
    expect(find.text('6.2 MB'), findsNWidgets(2));
    expect(problemCounts, isEmpty);

    expect(find.text('transactions'), findsNothing);
    await tester.tap(find.text('finances'));
    await tester.pump();
    expect(find.text('10,105'), findsOneWidget);
    expect(find.text('Empty: sync_state'), findsOneWidget);
    expectNoTextCutOff(tester);
    await updateScreenshot(tester, 'backups-iphone14promax');

    await tester.tap(find.text('finances'));
    await tester.pump();
    expect(find.text('transactions'), findsNothing);
  });

  testWidgets('problems lead and are counted on the tab', (tester) async {
    final List<int> problemCounts = await openBackups(
      tester,
      screen: EScreenFixture.ethansIphone,
      report: reportWithProblems,
    );
    expect(find.text('2 backup problems'), findsOneWidget);
    expect(
      find.text('5 of 6 apps backed up in the last round'),
      findsOneWidget,
    );
    expect(find.text('1 failed'), findsOneWidget);
    expect(problemCounts, [2]);
    expectNoTextCutOff(tester);
    await updateScreenshot(tester, 'backups-problems-iphone14promax');
  });

  testWidgets('the Mac shows the largest app until another is selected', (
    tester,
  ) async {
    await openBackups(
      tester,
      screen: EScreenFixture.macWindow(width: 1440, height: 900),
      report: goodReport,
    );
    expect(find.text('cardio_route_points'), findsOneWidget);
    expectNoTextCutOff(tester);
    await updateScreenshot(tester, 'backups-mac');

    await tester.tap(find.text('health'));
    await tester.pump();
    expect(find.text('check_ins'), findsOneWidget);
    expect(find.text('cardio_route_points'), findsNothing);

    await tester.tap(find.text('stocks'));
    await tester.pump();
    expect(find.text('Empty: comparison_views'), findsOneWidget);
  });

  testWidgets('the narrowest two-pane window cuts nothing off', (tester) async {
    await openBackups(
      tester,
      screen: EScreenFixture.macWindow(width: 900, height: 700),
      report: reportWithProblems,
    );
    expectNoTextCutOff(tester);
    await updateScreenshot(tester, 'backups-problems-mac-narrow');
  });
}
