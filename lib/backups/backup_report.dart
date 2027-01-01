import 'backup_problem_labels.dart';

import 'package:clock/clock.dart';
import 'package:ethan_utils/headless.dart';

import 'postgres_dump.dart';
import 'sync_database_backup.dart';

/// Something wrong with the backups now. [databaseName] is null when it is
/// about all of them.
class const BackupProblem({
  final String? databaseName,
  required final String label,
  required final String detail,
});

/// One app's newest backup and what it holds.
class const AppBackup({
  required final SyncDatabaseBackup database,

  /// Largest first. Empty when there is no backup or it cannot be read.
  required final List<DumpedTable> tables,

  /// Why the newest dump could not be read. Null when it was, or there is none.
  final String? unreadableReason,
}) {
  int get rowCount => tables.fold(0, (total, table) => total + table.rowCount);

  int get byteCount =>
      tables.fold(0, (total, table) => total + table.byteCount);

  bool get isReadable =>
      database.lastBackupAt != null && unreadableReason == null;

  factory fromJson(Map<String, dynamic> json) {
    return AppBackup(
      database: SyncDatabaseBackup.fromJson(
        json['database'] as Map<String, dynamic>,
      ),
      tables: (json['tables'] as List<dynamic>).mapL(
        (tableJson) => DumpedTable.fromJson(tableJson as Map<String, dynamic>),
      ),
      unreadableReason: json['unreadableReason'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
    'database': database.toJson(),
    'tables': tables.mapL((table) => table.toJson()),
    if (unreadableReason != null) 'unreadableReason': unreadableReason,
  };
}

/// Every sync app's backup on this Mac: the last nightly round, what is wrong
/// now, and what each backup holds.
class const BackupReport({
  /// By name.
  required final List<AppBackup> apps,

  /// When the newest round this Mac knows of finished on the home server.
  final DateTime? lastRoundAt,

  /// When this Mac last reached the home server to copy backups. The copy
  /// runs hourly, whether or not there is a new round.
  final DateTime? lastCopiedAt,

  /// When the weekly restore check last ran.
  final DateTime? lastRestoreCheckAt,

  /// Warnings from the last round that are about no one app.
  final List<String> homeServerWarnings = const [],
}) {
  /// One failed hour is normal while the Mac sleeps or is away from home. The
  /// pull app gives its own notice after the same time.
  static const copyStaleAfter = Duration(hours: 24);

  /// The same limit that turns an app's row red, so the two never disagree.
  static const Duration roundStaleAfter = SyncDatabaseBackup.overdueAfter;

  /// It runs every Sunday.
  static const restoreCheckStaleAfter = Duration(days: 8);

  /// A round takes minutes, so a dump this much older is from an earlier one.
  static const _roundSpan = Duration(hours: 12);

  /// Null for a folder that is no sync app.
  AppBackup? appFor(String databaseName) => apps
      .where((app) => app.database.databaseName == databaseName)
      .firstOrNull;

  /// Whether [app]'s row is red: it has a problem of its own, or its newest
  /// backup is overdue along with everyone's.
  bool isAtRisk(AppBackup app) =>
      app.database.isOverdue || problemsOf(app).isNotEmpty;

  /// [problems] in a few words.
  String get verdict => switch (problems.length) {
    0 => 'No backup problems',
    1 => '1 backup problem',
    final int count => '$count backup problems',
  };

  bool isInLastRound(AppBackup app) {
    final DateTime? backupAt = app.database.lastBackupAt;
    if (backupAt == null || lastRoundAt == null) return false;
    return lastRoundAt!.difference(backupAt) < _roundSpan;
  }

  /// Those about every app first, then by app. None when there is no app to
  /// back up.
  List<BackupProblem> get problems {
    if (apps.isEmpty) return const [];
    return [
      ?_whyNoNewBackups,
      ?_restoreCheckOverdue,
      for (final warning in homeServerWarnings)
        BackupProblem(label: homeServerWarning, detail: warning),
      for (final app in apps) ...problemsOf(app),
    ];
  }

  bool get _copyHasStopped =>
      lastCopiedAt != null && _isOlderThan(lastCopiedAt!, copyStaleAfter);

  bool _isOlderThan(DateTime moment, Duration age) =>
      clock.now().difference(moment) > age;

  /// When copying has stopped, whether new rounds ran is unknown, so that is
  /// the one problem to report.
  BackupProblem? get _whyNoNewBackups {
    if (_copyHasStopped) {
      return BackupProblem(
        label: 'Not reaching the home server',
        detail:
            'The Mac last copied backups ${lastCopiedAt!.relativeTimeAgo()}. '
            'Anything newer is only on the home server.',
      );
    }
    if (lastRoundAt == null) {
      return const BackupProblem(
        label: 'No backups on the Mac',
        detail: 'No nightly round has been copied from the home server.',
      );
    }
    if (!_isOlderThan(lastRoundAt!, roundStaleAfter)) return null;
    return BackupProblem(
      label: nightlyBackupsStopped,
      detail:
          'The home server last ran a round '
          '${lastRoundAt!.relativeTimeAgo()}.',
    );
  }

  BackupProblem? get _restoreCheckOverdue {
    if (_copyHasStopped || lastRoundAt == null) return null;
    if (lastRestoreCheckAt == null) {
      return const BackupProblem(
        label: 'Never restore-checked',
        detail: 'The home server test-restores every backup on Sundays.',
      );
    }
    if (!_isOlderThan(lastRestoreCheckAt!, restoreCheckStaleAfter)) return null;
    return BackupProblem(
      label: restoreCheckOverdue,
      detail:
          'It runs on Sundays and last ran '
          '${lastRestoreCheckAt!.relativeTimeAgo()}.',
    );
  }

  /// What is wrong with [app]'s own backup, leaving out what is wrong with
  /// every backup.
  List<BackupProblem> problemsOf(AppBackup app) {
    final SyncDatabaseBackup database = app.database;
    BackupProblem problem(String label, String detail) => BackupProblem(
      databaseName: database.databaseName,
      label: label,
      detail: detail,
    );
    final String newestBackup = database.lastBackupAt == null
        ? 'There is no backup of it on the Mac.'
        : 'Its newest backup is from '
              '${database.lastBackupAt!.relativeTimeAgo()}.';
    return [
      for (final dumpRunProblem in database.dumpRunProblems)
        problem(
          lastBackupFailed,
          // The server's plain "dump failed" adds nothing to the label.
          dumpRunProblem.endsWith(': dump failed')
              ? newestBackup
              : '${dumpRunProblem.replaceFirst('${database.databaseName}: ', '').capitalize}. '
                    '$newestBackup',
        ),
      // With no round at all, that is already the problem for every app.
      if (database.dumpRunProblems.isEmpty &&
          lastRoundAt != null &&
          !isInLastRound(app))
        problem('Not in the last round', newestBackup)
      // A round's first dumps pass the limit a little before the round does.
      else if (database.dumpRunProblems.isEmpty &&
          database.isOverdue &&
          _whyNoNewBackups == null)
        problem('Backup overdue', newestBackup),
      if (app.unreadableReason != null)
        problem('Backup cannot be read', '${app.unreadableReason}.'),
      if (database.restoreCheck != null && !database.restoreCheck!.passed)
        problem(
          restoreCheckFailed,
          '${database.restoreCheck!.outcome.capitalize}, '
          '${database.restoreCheck!.checkedAt.relativeTimeAgo()}.',
        ),
    ];
  }

  factory fromJson(Map<String, dynamic> json) {
    DateTime? moment(String key) => switch (json[key]) {
      final String iso8601 => DateTime.parse(iso8601),
      _ => null,
    };
    return BackupReport(
      apps: (json['apps'] as List<dynamic>).mapL(
        (appJson) => AppBackup.fromJson(appJson as Map<String, dynamic>),
      ),
      lastRoundAt: moment('lastRoundAt'),
      lastCopiedAt: moment('lastCopiedAt'),
      lastRestoreCheckAt: moment('lastRestoreCheckAt'),
      homeServerWarnings: (json['homeServerWarnings'] as List<dynamic>)
          .cast<String>(),
    );
  }

  Map<String, dynamic> toJson() => {
    'apps': apps.mapL((app) => app.toJson()),
    'lastRoundAt': lastRoundAt?.toUtc().toIso8601String(),
    'lastCopiedAt': lastCopiedAt?.toUtc().toIso8601String(),
    'lastRestoreCheckAt': lastRestoreCheckAt?.toUtc().toIso8601String(),
    'homeServerWarnings': homeServerWarnings,
  };
}
