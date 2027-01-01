import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/backups/backup_report.dart';
import 'package:workbench/backups/backup_report_reader.dart';
import 'package:workbench/backups/mac_backups_folder.dart';

import 'support/sample_postgres_dump.dart';

/// The report on a backups folder laid out as the home server and the pull app
/// leave it.
void main() {
  late Directory workspace;
  late Directory backups;
  late BackupReportReader reader;
  final DateTime now = clock.now();

  setUp(() async {
    workspace = await Directory.systemTemp.createTemp('workbench_backups_');
    addTearDown(() => workspace.delete(recursive: true));
    backups = Directory(path.join(workspace.path, 'backups'))..createSync();
    reader = BackupReportReader(
      flutterRoots: [path.join(workspace.path, 'Flutter')],
      macBackupsFolder: MacBackupsFolder(backups.path),
    );
  });

  void addSyncApp(String appName) => File(
    path.join(workspace.path, 'Flutter', appName, 'db', 'powersync.yaml'),
  ).createSync(recursive: true);

  void addDump(
    String appName, {
    required Duration ago,
    List<String> rows = const ['1'],
    int? cutTo,
  }) {
    final DateTime writtenAt = now.subtract(ago);
    final String date = writtenAt.toIso8601String().substring(0, 10);
    final List<int> dump = SamplePostgresDump.write({appName: rows});
    File(path.join(backups.path, appName, '${appName}_$date.dump'))
      ..createSync(recursive: true)
      ..writeAsBytesSync(dump.sublist(0, cutTo))
      ..setLastModifiedSync(writtenAt);
  }

  void finishRound({
    required Duration ago,
    List<String> warnings = const [],
    Duration copiedAgo = const Duration(minutes: 20),
    Duration restoreCheckAgo = const Duration(days: 3),
    Map<String, String> restoreCheckOutcomes = const {},
  }) {
    String timeAgo(Duration ago) => now.subtract(ago).toUtc().toIso8601String();
    File(path.join(backups.path, 'last_dump_status.json')).writeAsStringSync(
      jsonEncode({'finishedAt': timeAgo(ago), 'warnings': warnings}),
    );
    File(path.join(backups.path, 'last_restore_check.json')).writeAsStringSync(
      jsonEncode({
        'finishedAt': timeAgo(restoreCheckAgo),
        'results': [
          for (final MapEntry(key: appName, value: outcome)
              in restoreCheckOutcomes.entries)
            {'database': appName, 'outcome': outcome},
        ],
      }),
    );
    File(path.join(backups.path, '.last_successful_pull'))
      ..createSync()
      ..setLastModifiedSync(now.subtract(copiedAgo));
  }

  /// As a phone gets it, which is where the problems are worked out.
  Future<BackupReport> readOverHttp() async => BackupReport.fromJson(
    jsonDecode(jsonEncode((await reader.read()).toJson()))
        as Map<String, dynamic>,
  );

  Future<List<(String?, String)>> problems() async => [
    for (final problem in (await readOverHttp()).problems)
      (problem.databaseName, problem.label),
  ];

  test('a good round has no problems and counts the newest dump', () async {
    addSyncApp('books');
    addSyncApp('health');
    Directory(path.join(workspace.path, 'Flutter', 'ethan_ui')).createSync();
    addDump('books', ago: const Duration(days: 1, hours: 9));
    addDump('books', ago: const Duration(hours: 9), rows: ['1', '2']);
    addDump('health', ago: const Duration(hours: 9));
    finishRound(ago: const Duration(hours: 9));

    final BackupReport report = await readOverHttp();
    expect(report.problems, isEmpty);
    expect(
      report.apps.map((app) => (app.database.databaseName, app.rowCount)),
      [('books', 2), ('health', 1)],
    );
    expect(report.apps.every(report.isInLastRound), isTrue);
  });

  test('a newer dump replaces the one already read', () async {
    addSyncApp('books');
    addDump('books', ago: const Duration(days: 1));
    finishRound(ago: const Duration(days: 1));
    expect((await reader.read()).apps.single.rowCount, 1);
    addDump('books', ago: Duration.zero, rows: ['1', '2', '3']);
    expect((await reader.read()).apps.single.rowCount, 3);
  });

  test('each way one app can go wrong names that app', () async {
    for (final appName in ['books', 'health', 'stocks', 'viant', 'workouts']) {
      addSyncApp(appName);
    }
    addDump('books', ago: const Duration(days: 1, hours: 9));
    addDump('health', ago: const Duration(days: 1, hours: 9));
    addDump('viant', ago: const Duration(hours: 9), cutTo: 200);
    addDump('workouts', ago: const Duration(hours: 9));
    finishRound(
      ago: const Duration(hours: 9),
      warnings: ['books: dump failed', 'inactive replication slot holds 3 GB'],
      restoreCheckOutcomes: {'workouts': 'restore failed', 'books': 'ok'},
    );
    expect(await problems(), [
      (null, 'Home server warning'),
      ('books', 'Last backup failed'),
      ('health', 'Not in the last round'),
      ('stocks', 'Not in the last round'),
      ('viant', 'Backup cannot be read'),
      ('workouts', 'Restore check failed'),
    ]);
  });

  test('one cause for every app is one problem', () async {
    for (final appName in ['books', 'health']) {
      addSyncApp(appName);
      addDump(appName, ago: const Duration(days: 9));
    }
    finishRound(
      ago: const Duration(days: 9),
      restoreCheckAgo: const Duration(days: 3),
    );
    expect(await problems(), [(null, 'Nightly backups have stopped')]);

    // Out of reach, whether the server still runs its rounds is unknown.
    finishRound(
      ago: const Duration(days: 9),
      copiedAgo: const Duration(days: 9),
      restoreCheckAgo: const Duration(days: 10),
    );
    expect(await problems(), [(null, 'Not reaching the home server')]);
  });

  test('an app whose row is red always has a problem here', () async {
    addSyncApp('books');
    for (final roundHours in [1, 27, 39, 40, 41, 47, 49, 90]) {
      // Dumps are written over the minutes before their round finishes.
      for (final dumpLead in const [Duration.zero, Duration(minutes: 90)]) {
        addDump('books', ago: Duration(hours: roundHours) + dumpLead);
        finishRound(ago: Duration(hours: roundHours, seconds: 1));
        final BackupReport report = await readOverHttp();
        expect(
          report.problems.isNotEmpty,
          report.apps.single.database.isOverdue,
          reason: 'round $roundHours h ago, dump $dumpLead before it',
        );
        backups.listSync().whereType<Directory>().forEach(
          (folder) => folder.deleteSync(recursive: true),
        );
      }
    }
  });

  test('a restore check that stopped running is a problem', () async {
    addSyncApp('books');
    addDump('books', ago: const Duration(hours: 9));
    finishRound(
      ago: const Duration(hours: 9),
      restoreCheckAgo: const Duration(days: 9),
    );
    expect(await problems(), [(null, 'Restore check overdue')]);
  });

  test('an empty backups folder is one problem', () async {
    addSyncApp('books');
    addSyncApp('health');
    expect(await problems(), [(null, 'No backups on the Mac')]);
  });
}
