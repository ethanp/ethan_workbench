import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../../backups/backup_problem_labels.dart';
import '../../dashboard/dashboard_report.dart';

/// What the home server's own backup runs say is wrong, read from the status
/// files they leave, so that it is known while the Mac sleeps.
class const HomeServerBackups(final String folder) {
  /// The limits the Mac holds the same runs to.
  static const _roundStaleAfter = Duration(hours: 40);
  static const _restoreCheckStaleAfter = Duration(days: 8);

  /// A warning about one database's dump: `books: dump failed`. The roles'
  /// dump is of no one app.
  static final _databaseWarning = RegExp(r'^(?!globals:)([a-z_]+): (.*)$');

  Future<List<DashboardAlert>> alerts(DateTime now) async {
    final Map<String, dynamic>? dumpRun = await _status(
      'last_dump_status.json',
    );
    final Map<String, dynamic>? restoreCheck = await _status(
      'last_restore_check.json',
    );
    return [
      if (dumpRun == null)
        _alert(
          cause: 'blind:backup-status',
          kind: AlertKind.blind,
          title: 'Backups',
          detail: 'The home server cannot read how its last backup went',
        )
      else ...[
        for (final warning in dumpRun['warnings'] as List<dynamic>? ?? const [])
          _dumpWarning(warning as String),
        if (_isOlderThan(dumpRun, now, _roundStaleAfter))
          _failure(null, nightlyBackupsStopped, 'No round has run since'),
      ],
      if (restoreCheck != null) ...[
        if (_isOlderThan(restoreCheck, now, _restoreCheckStaleAfter))
          _failure(null, restoreCheckOverdue, 'It runs on Sundays'),
        for (final result
            in restoreCheck['results'] as List<dynamic>? ?? const [])
          if ((result as Map<String, dynamic>)['outcome'] != 'ok')
            _failure(
              result['database'] as String,
              restoreCheckFailed,
              result['outcome'] as String,
            ),
      ],
    ];
  }

  DashboardAlert _dumpWarning(String warning) {
    final RegExpMatch? named = _databaseWarning.firstMatch(warning);
    if (named == null) return _failure(null, homeServerWarning, warning);
    return _failure(named[1], lastBackupFailed, named[2]!);
  }

  DashboardAlert _failure(String? databaseName, String label, String detail) =>
      _alert(
        cause: backupAlertCause(databaseName, label),
        kind: AlertKind.failed,
        title: databaseName == null ? 'Backups' : '$databaseName backup',
        detail: '$label: $detail',
      );

  DashboardAlert _alert({
    required String cause,
    required AlertKind kind,
    required String title,
    required String detail,
  }) => DashboardAlert(
    cause: cause,
    kind: kind,
    title: title,
    detail: detail,
    grain: DashboardGrain.mac,
    evidence: AlertEvidence.backups,
  );

  bool _isOlderThan(Map<String, dynamic> run, DateTime now, Duration age) {
    final DateTime? finishedAt = DateTime.tryParse(
      run['finishedAt'] as String? ?? '',
    );
    return finishedAt != null && now.difference(finishedAt) > age;
  }

  /// Null when it is missing, or half written by a run under way.
  Future<Map<String, dynamic>?> _status(String fileName) async {
    try {
      return jsonDecode(await File(path.join(folder, fileName)).readAsString())
          as Map<String, dynamic>;
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }
}
