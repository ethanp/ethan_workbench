/// The server's weekly check (`weekly-restore-check.sh`) that restores an
/// app's newest dump into a scratch database and compares it with the live
/// one. The strongest proof a backup is usable.
class const DatabaseRestoreCheck({
  required final DateTime checkedAt,

  /// `ok`, `missing or short tables`, `restore failed`, or `no dump`.
  required final String outcome,
}) {
  bool get passed => outcome == 'ok';

  factory fromJson(Map<String, dynamic> json) {
    return DatabaseRestoreCheck(
      checkedAt: DateTime.parse(json['checkedAt'] as String),
      outcome: json['outcome'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    'checkedAt': checkedAt.toUtc().toIso8601String(),
    'outcome': outcome,
  };
}
