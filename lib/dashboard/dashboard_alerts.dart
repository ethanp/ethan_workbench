import 'package:collection/collection.dart';

import '../agents/agent_work.dart';
import '../backups/backup_problem_labels.dart';
import '../backups/backup_report.dart';
import '../deploy/deploy_run_record.dart';
import '../feedback/received_feedback.dart';
import 'dashboard_report.dart';

/// Everything the Dashboard's alerts and sessions are decided from, as read at
/// [now]. This is the one place that decides them.
class const DashboardCircumstances({
  required final DateTime now,

  /// Open items.
  final List<ReceivedFeedback> feedback = const [],
  final List<AgentWork> agents = const [],

  /// Newest first.
  final List<DeployRunRecord> deploys = const [],
  final BackupReport? backups,

  /// Why no new work starts, each in a sentence.
  final List<String> capacityReasons = const [],

  /// Reporters that are silent, by a name for the cause, with what to say.
  final Map<String, String> silentReporters = const {},
  final List<MeasureSeries> series = const [],

  /// Why the home server cannot push to the phone.
  final String? phonePushProblem,
}) {
  /// A deploy that failed longer ago than this is history, not news.
  static const _failureStaysNews = Duration(days: 14);

  /// Red first, then newest.
  List<DashboardAlert> get alerts {
    final Map<String, DashboardAlert> byCause = {};
    for (final alert in [
      ..._failedDeploys,
      ..._stuckShipments,
      ..._backupFailures,
      ..._waitingOnUser,
      ..._stuckSessions,
      ..._passedLimits,
      if (phonePushProblem != null)
        DashboardAlert(
          cause: DashboardAlert.phonePushCause,
          kind: AlertKind.failed,
          title: 'Phone alerts',
          detail: phonePushProblem!,
          grain: DashboardGrain.mac,
        ),
      for (final reason in capacityReasons)
        DashboardAlert(
          cause: 'capacity:$reason',
          kind: AlertKind.capacity,
          title: 'New work is held',
          detail: reason,
          grain: DashboardGrain.mac,
        ),
      for (final MapEntry(key: reporter, value: said)
          in silentReporters.entries)
        DashboardAlert(
          cause: 'blind:$reporter',
          kind: AlertKind.blind,
          title: reporter,
          detail: said,
          grain: DashboardGrain.mac,
        ),
    ]) {
      byCause.putIfAbsent(alert.cause, () => alert);
    }
    return byCause.values.sorted((left, right) {
      if (left.kind != right.kind) {
        return left.kind.index.compareTo(right.kind.index);
      }
      final DateTime never = DateTime(0);
      return (right.since ?? never).compareTo(left.since ?? never);
    });
  }

  List<DashboardSession> get sessions {
    final List<DashboardSession> sessions = [];
    final Set<String> itemsListed = {};
    for (final item in feedback) {
      if (!item.status.isAtWork) continue;
      final AgentWork? agent = _agentOf(item);
      final bool isWaiting = agent?.state == AgentState.waitingForAnswer;
      itemsListed.add(item.id.substring(0, 8));
      sessions.add(
        DashboardSession(
          name: item.listName,
          state: isWaiting
              ? 'waiting'
              : item.progress?.isLikelyStuckAt(now) ?? false
              ? 'stuck'
              : 'working',
          detail: item.progress?.step ?? 'Starting',
          feedbackId: item.id,
        ),
      );
    }
    return [
      ...sessions,
      for (final agent in agents)
        if (agent.state.isUnfinished &&
            !itemsListed.contains(agent.feedbackIdStart))
          DashboardSession(
            name: agent.name,
            state: agent.state == AgentState.waitingForAnswer
                ? 'waiting'
                : 'working',
            detail: agent.changesCaption,
          ),
    ];
  }

  AgentWork? _agentOf(ReceivedFeedback item) => agents.firstWhereOrNull(
    (agent) => agent.feedbackIdStart == item.id.substring(0, 8),
  );

  Iterable<DashboardAlert> get _failedDeploys sync* {
    final Map<(String, String), DeployRunRecord> newest = {};
    for (final deploy in deploys) {
      if (deploy.outcome == DeployOutcome.ongoing ||
          deploy.outcome == DeployOutcome.cancelled) {
        continue;
      }
      newest.putIfAbsent((
        deploy.projectId,
        deploy.platform.name,
      ), () => deploy);
    }
    for (final deploy in newest.values) {
      if (deploy.outcome != DeployOutcome.failed) continue;
      final DateTime failedAt = deploy.finishedAt ?? deploy.startedAt;
      if (now.difference(failedAt) > _failureStaysNews) continue;
      yield DashboardAlert(
        cause: 'deploy:${deploy.projectId}:${deploy.platform.name}',
        kind: AlertKind.failed,
        title: '${deploy.appName} ${deploy.platform.label} install',
        detail: deploy.failure?.reason ?? 'The deploy failed',
        since: failedAt,
        occurrence: failedAt.toUtc().toIso8601String(),
        grain: DashboardGrain.factory,
        evidence: AlertEvidence.deploys,
      );
    }
  }

  Iterable<DashboardAlert> get _stuckShipments sync* {
    for (final item in feedback) {
      final StuckShipment? stuck = item.stuckShipment;
      if (stuck == null) continue;
      final String reason = stuck.reason.split('\n').first;
      yield DashboardAlert(
        cause: 'shipment:$reason',
        kind: AlertKind.failed,
        title: 'The factory cannot ship',
        detail: reason,
        since: stuck.since,
        grain: DashboardGrain.factory,
        evidence: AlertEvidence.feedback,
        feedbackId: item.id,
      );
    }
  }

  Iterable<DashboardAlert> get _backupFailures sync* {
    for (final problem in backups?.problems ?? const <BackupProblem>[]) {
      yield DashboardAlert(
        cause: backupAlertCause(problem.databaseName, problem.label),
        kind: AlertKind.failed,
        title: problem.databaseName == null
            ? 'Backups'
            : '${problem.databaseName} backup',
        detail: '${problem.label}: ${problem.detail}',
        grain: DashboardGrain.mac,
        evidence: AlertEvidence.backups,
      );
    }
  }

  /// An item that waits, and a session that asks; a session on an item is told
  /// once, as that item.
  Iterable<DashboardAlert> get _waitingOnUser sync* {
    final Set<String> itemIdStarts = {};
    for (final item in feedback) {
      final AgentWork? agent = _agentOf(item);
      final bool isAsking =
          item.status.isAtWork && agent?.state == AgentState.waitingForAnswer;
      if (!item.status.needsUser && !isAsking) continue;
      itemIdStarts.add(item.id.substring(0, 8));
      yield DashboardAlert(
        cause: 'item:${item.id}',
        kind: AlertKind.needsYou,
        title: item.status.needsUserLabel ?? 'Question',
        detail: item.listName,
        since: isAsking ? agent!.stateSince : item.progress?.updatedAt,
        // A new question, or a new thing it waits for, is a new happening.
        occurrence: isAsking
            ? agent!.stateSince?.toUtc().toIso8601String() ?? ''
            : item.status.name,
        grain: DashboardGrain.agents,
        evidence: AlertEvidence.feedback,
        feedbackId: item.id,
      );
    }
    for (final agent in agents) {
      if (agent.state != AgentState.waitingForAnswer ||
          itemIdStarts.contains(agent.feedbackIdStart)) {
        continue;
      }
      yield DashboardAlert(
        cause: 'session:${agent.sessionId}',
        kind: AlertKind.needsYou,
        title: 'Waiting for an answer',
        detail: agent.name,
        since: agent.stateSince,
        occurrence: agent.stateSince?.toUtc().toIso8601String() ?? '',
        grain: DashboardGrain.agents,
      );
    }
  }

  Iterable<DashboardAlert> get _stuckSessions sync* {
    for (final session in sessions) {
      if (session.state != 'stuck') continue;
      final ReceivedFeedback item = feedback.firstWhere(
        (item) => item.id == session.feedbackId,
      );
      yield DashboardAlert(
        cause: 'stuck:${item.id}',
        kind: AlertKind.stuck,
        title: session.name,
        detail: session.detail,
        since: item.progress!.stepStartedAt ?? item.progress!.updatedAt,
        occurrence:
            item.progress!.stepStartedAt?.toUtc().toIso8601String() ?? '',
        grain: DashboardGrain.agents,
        evidence: AlertEvidence.feedback,
        feedbackId: item.id,
      );
    }
  }

  Iterable<DashboardAlert> get _passedLimits sync* {
    for (final each in series) {
      if (!each.isOverLimit) continue;
      yield DashboardAlert(
        cause: 'limit:${each.measure.name}:${each.subject ?? ''}',
        kind: AlertKind.overLimit,
        title:
            '${each.subject ?? 'Workbench'} ${each.measure.title.toLowerCase()}',
        detail:
            '${each.measure.figure(each.latest!)}, limit '
            '${each.measure.figure(each.limit!)}',
        since: each.days
            .lastWhereOrNull((day) => day.value <= each.limit!)
            ?.start,
        grain: each.measure.grain,
      );
    }
  }
}
