import 'package:clock/clock.dart';

import 'database_restore_check.dart';

/// A sync app's database (`Flutter/<app>/db/powersync.yaml`) and when its
/// newest nightly dump was made, as copied to this Mac by
/// `infra/backup/pull_database_dumps` into `~/Backups/postgres/<app>/`.
///
/// [lastBackupAt] is null when no dump of the database is on this Mac.
/// [dumpRunProblems] are this database's warnings from the server's latest
/// nightly dump run (`last_dump_status.json`: dump failed, or the dump did not
/// read back). [restoreCheck] is null until the weekly restore check has
/// covered the database.
class const SyncDatabaseBackup({
  required final String databaseName,
  final DateTime? lastBackupAt,
  final List<String> dumpRunProblems = const [],
  final DatabaseRestoreCheck? restoreCheck,
}) {
  /// Past one nightly round plus the wait for the Mac's next copy, even when
  /// it slept through the morning, but short of a second round.
  static const Duration overdueAfter = Duration(hours: 40);

  bool get isOverdue =>
      lastBackupAt == null ||
      clock.now().difference(lastBackupAt!) > overdueAfter;

  factory fromJson(Map<String, dynamic> json) {
    final lastBackupAtJson = json['lastBackupAt'];
    final restoreCheckJson = json['restoreCheck'] as Map<String, dynamic>?;
    return SyncDatabaseBackup(
      databaseName: json['databaseName'] as String,
      lastBackupAt: lastBackupAtJson is String
          ? DateTime.tryParse(lastBackupAtJson)
          : null,
      dumpRunProblems: (json['dumpRunProblems'] as List<dynamic>? ?? const [])
          .cast<String>(),
      restoreCheck: restoreCheckJson == null
          ? null
          : DatabaseRestoreCheck.fromJson(restoreCheckJson),
    );
  }

  Map<String, dynamic> toJson() => {
    'databaseName': databaseName,
    if (lastBackupAt != null)
      'lastBackupAt': lastBackupAt!.toUtc().toIso8601String(),
    if (dumpRunProblems.isNotEmpty) 'dumpRunProblems': dumpRunProblems,
    if (restoreCheck != null) 'restoreCheck': restoreCheck!.toJson(),
  };
}
