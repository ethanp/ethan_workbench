import 'dart:convert';

import 'deploy_job.dart';
import 'deploy_platform.dart';

/// One persisted deploy from the ledger (history list row).
class const DeployRunRecord({
  required final String runId,
  required final String projectId,
  required final String projectName,
  required final DeployPlatform platform,
  required final bool force,
  required final DeployJobStatus status,
  required final DateTime startedAt,
  final DateTime? finishedAt,
  final int? exitCode,

  /// Wall time of each stage that completed, by checklist stage id; empty for
  /// runs recorded before stage times were kept.
  final Map<String, Duration> stageDurations = const {},
}) {
  /// Wall time from start to finish, or to now while still running.
  Duration get elapsed {
    final end = finishedAt ?? DateTime.now();
    return end.difference(startedAt);
  }

  factory fromLedgerRow(Map<String, Object?> row) {
    final finishedMillis = row['finished_at'] as int?;
    return DeployRunRecord(
      runId: row['id'] as String,
      projectId: row['project_id'] as String,
      projectName: row['project_name'] as String,
      platform: DeployPlatform.fromName(row['platform'] as String),
      force: (row['force'] as int? ?? 0) != 0,
      status: DeployJobStatus.fromName(row['status'] as String),
      startedAt: DateTime.fromMillisecondsSinceEpoch(row['started_at'] as int),
      finishedAt: finishedMillis == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(finishedMillis),
      exitCode: row['exit_code'] as int?,
      stageDurations: stageDurationsFromJson(row['stage_durations'] as String?),
    );
  }

  /// `{"building": 41000, ...}` (milliseconds per stage id), or empty.
  static Map<String, Duration> stageDurationsFromJson(String? json) {
    if (json == null || json.isEmpty) return const {};
    final stageMilliseconds = jsonDecode(json) as Map<String, dynamic>;
    return {
      for (final entry in stageMilliseconds.entries)
        entry.key: Duration(milliseconds: entry.value as int),
    };
  }

  static String stageDurationsToJson(Map<String, Duration> stageDurations) {
    return jsonEncode({
      for (final entry in stageDurations.entries)
        entry.key: entry.value.inMilliseconds,
    });
  }

  factory fromJson(Map<String, dynamic> json) {
    return DeployRunRecord(
      runId: json['runId'] as String,
      projectId: json['projectId'] as String,
      projectName: json['projectName'] as String,
      platform: DeployPlatform.fromName(json['platform'] as String),
      force: json['force'] as bool? ?? false,
      status: DeployJobStatus.fromName(json['status'] as String),
      startedAt: DateTime.parse(json['startedAt'] as String),
      finishedAt: json['finishedAt'] == null
          ? null
          : DateTime.parse(json['finishedAt'] as String),
      exitCode: json['exitCode'] as int?,
      stageDurations: stageDurationsFromJson(json['stageDurations'] as String?),
    );
  }

  Map<String, dynamic> toJson() => {
    'runId': runId,
    'projectId': projectId,
    'projectName': projectName,
    'platform': platform.name,
    'force': force,
    'status': status.name,
    'startedAt': startedAt.toIso8601String(),
    'finishedAt': finishedAt?.toIso8601String(),
    'exitCode': exitCode,
    'stageDurations': stageDurationsToJson(stageDurations),
  };
}
