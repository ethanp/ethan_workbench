import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:ethan_utils/headless.dart';

import 'active_deploy_completion.dart';
import 'deploy_checklist.dart';
import 'deploy_failure.dart';
import 'deploy_job.dart';
import 'deploy_platform.dart';
import 'deployed_changes.dart';
import '../version_skew/known_names.dart';

/// How a deploy ended, as the Deploys screen tells it. Unlike [DeployJobStatus] it sets
/// apart a deploy that found nothing changed and so installed nothing.
enum DeployOutcome({final String? _label}) {
  ongoing(label: 'Deploying'),
  succeeded(),
  notOnPhone(label: 'Not on iPhone'),
  unchanged(label: 'No change'),
  cancelled(),
  failed(),

  /// Another version of Workbench named a status this one does not know.
  unknown();

  String get label => _label ?? nameAsCapitalizedWords;
}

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
  final String? batchId,
  final DateTime? requestedAt,
  final DateTime? dispatchedAt,
  final List<DeployChecklistItem> checklist = const [],

  /// Wall time of each stage that completed, by checklist stage id; empty for
  /// runs recorded before stage times were kept.
  final Map<String, Duration> stageDurations = const {},

  /// Set when the deploy failed on its own. Null for a failed deploy reported
  /// by a daemon that does not send it.
  final DeployFailure? failure,

  /// Who asked for it, as `Claude session “Fix sleep chart”` or
  /// `iPhone app`. Null for runs recorded before this was kept.
  final String? requestedBy,

  /// Null when not known, as for runs recorded before this was kept.
  final DeployedChanges? changes,
}) {
  /// Most runs one request for history returns.
  static const historyPageSize = 100;

  DeployOutcome get outcome {
    if (status == DeployJobStatus.unknown) return DeployOutcome.unknown;
    if (!status.isTerminal) return DeployOutcome.ongoing;
    if (status == DeployJobStatus.cancelled) return DeployOutcome.cancelled;
    if (status.isFailed) return DeployOutcome.failed;
    if (status == DeployJobStatus.notOnPhone) return DeployOutcome.notOnPhone;
    // A deploy that finds nothing changed stops after its first stage.
    final bool stoppedAfterChecking =
        stageDurations.length == 1 && stageDurations.containsKey('checking');
    return stoppedAfterChecking
        ? DeployOutcome.unchanged
        : DeployOutcome.succeeded;
  }

  /// The app's name without its platform: `viant_ios` and `viant_macos` are
  /// both `viant`.
  String get appName => projectName.endsWith('_${platform.name}')
      ? projectName.substring(0, projectName.length - platform.name.length - 1)
      : projectName;

  /// Wall time from start to finish, or to now while still running.
  Duration get elapsed {
    final end = finishedAt ?? clock.now();
    return end.difference(startedAt);
  }

  /// A cancel used to be recorded as failed, with only its [log]'s last line to
  /// tell.
  static DeployJobStatus statusFromLedger(String name, {String? log}) {
    final DeployJobStatus status = DeployJobStatus.values.namedOr(
      name,
      .unknown,
    );
    final bool endsInCancel =
        log?.trimRight().endsWith(ActiveDeployCompletion.cancelledLogLine) ??
        false;
    return status.isFailed && endsInCancel ? DeployJobStatus.cancelled : status;
  }

  /// [row] holds a failed run's log, or its tail, as `failed_log`.
  factory fromLedgerRow(Map<String, Object?> row) {
    final finishedMillis = row['finished_at'] as int?;
    final Map<String, Duration> stageDurations = stageDurationsFromJson(
      row['stage_durations'] as String?,
    );
    final failedLog = row['failed_log'] as String?;
    final DeployJobStatus status = statusFromLedger(
      row['status'] as String,
      log: failedLog,
    );
    return DeployRunRecord(
      runId: row['id'] as String,
      projectId: row['project_id'] as String,
      projectName: row['project_name'] as String,
      platform: DeployPlatform.values.named(row['platform']),
      force: (row['force'] as int? ?? 0) != 0,
      status: status,
      startedAt: DateTime.fromMillisecondsSinceEpoch(row['started_at'] as int),
      finishedAt: finishedMillis == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(finishedMillis),
      exitCode: row['exit_code'] as int?,
      batchId: row['batch_id'] as String?,
      requestedAt: optionalTimestamp(row['requested_at']),
      dispatchedAt: optionalTimestamp(row['dispatched_at']),
      checklist: checklistFromLedger(row['checklist'] as String?),
      stageDurations: stageDurations,
      failure: failedLog == null || !status.isFailed
          ? null
          : DeployFailure.fromLog(failedLog, stageDurations: stageDurations),
      requestedBy: row['requested_by'] as String?,
      changes: changesFromLedger(row['changes'] as String?),
    );
  }

  static DateTime? optionalTimestamp(Object? value) =>
      value is int ? DateTime.fromMillisecondsSinceEpoch(value) : null;

  static List<DeployChecklistItem> checklistFromLedger(String? json) =>
      json == null
      ? const []
      : (jsonDecode(json) as List<dynamic>).mapL(
          (item) => DeployChecklistItem.fromJson(item as Map<String, dynamic>),
        );

  static DeployedChanges? changesFromLedger(String? json) => json == null
      ? null
      : DeployedChanges.fromJson(jsonDecode(json) as Map<String, dynamic>);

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
      platform: DeployPlatform.values.named(json['platform']),
      force: json['force'] as bool? ?? false,
      status: DeployJobStatus.values.namedOr(json['status'], .unknown),
      startedAt: DateTime.parse(json['startedAt'] as String),
      finishedAt: json['finishedAt'] == null
          ? null
          : DateTime.parse(json['finishedAt'] as String),
      exitCode: json['exitCode'] as int?,
      batchId: json['batchId'] as String?,
      requestedAt: DateTime.tryParse(json['requestedAt'] as String? ?? ''),
      dispatchedAt: DateTime.tryParse(json['dispatchedAt'] as String? ?? ''),
      checklist: checklistFromLedger(json['checklist'] as String?),
      stageDurations: stageDurationsFromJson(json['stageDurations'] as String?),
      failure: json['failure'] == null
          ? null
          : DeployFailure.fromJson(json['failure'] as Map<String, dynamic>),
      requestedBy: json['requestedBy'] as String?,
      changes: json['changes'] == null
          ? null
          : DeployedChanges.fromJson(json['changes'] as Map<String, dynamic>),
    );
  }

  Map<String, dynamic> toJson() => {
    'runId': runId,
    'projectId': projectId,
    'projectName': projectName,
    'platform': platform.name,
    'force': force,
    'status': status.name,
    // For the command line, which cannot load this class.
    'outcome': outcome.label,
    'startedAt': startedAt.toIso8601String(),
    'finishedAt': finishedAt?.toIso8601String(),
    'exitCode': exitCode,
    'batchId': ?batchId,
    'requestedAt': ?requestedAt?.toIso8601String(),
    'dispatchedAt': ?dispatchedAt?.toIso8601String(),
    if (checklist.isNotEmpty)
      'checklist': jsonEncode(checklist.mapL((item) => item.toJson())),
    'stageDurations': stageDurationsToJson(stageDurations),
    'failure': ?failure?.toJson(),
    'requestedBy': ?requestedBy,
    'changes': ?changes?.toJson(),
  };
}
