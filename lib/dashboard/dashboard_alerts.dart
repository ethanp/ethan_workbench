import 'package:collection/collection.dart';

import '../agents/agent_work.dart';
import '../backups/backup_problem_labels.dart';
import '../backups/backup_report.dart';
import '../deploy/deploy_run_record.dart';
import '../session_bays/answer_wait.dart';
import '../session_bays/bay_hold.dart';
import '../session_bays/session_bays.dart';
import '../factory/factory_hold.dart';
import '../feedback/feedback_status.dart';
import '../feedback/received_feedback.dart';
import '../mac_link/mac_link_outage.dart';
import '../power/mac_power_reading.dart';
import '../claude_limits/claude_plan_limits.dart';
import 'dashboard_report.dart';

/// Everything the Dashboard's room, alerts, sessions and changes are decided
/// from, as read at [now]. This is the one place that decides them.
class const DashboardCircumstances({
  required final DateTime now,

  /// Open and resolved items; null when they could not be read.
  final List<ReceivedFeedback>? feedback = const [],
  final List<AgentWork> agents = const [],

  /// Newest first.
  final List<DeployRunRecord> deploys = const [],
  final BackupReport? backups,

  final bool isIntakeClosed = false,
  final double? freeDiskGB,
  final double? diskSizeGB,
  final bool isMemoryShort = false,
  final ThermalPressure? thermalPressure,
  final ClaudePlanLimits? claudeLimits,

  /// The bays kept from new work while the factory ships.
  final List<BayHold> bayHolds = const [],

  /// Reporters that are silent, by a name for the cause, with what to say.
  final Map<String, String> silentReporters = const {},
  final List<MeasureSeries> series = const [],

  /// Why the home server cannot push to the phone.
  final String? phonePushProblem,
  final MacLinkOutage? linkOutage,
}) {
  /// A deploy that failed longer ago than this is history, not news.
  static const _failureStaysNews = Duration(days: 14);

  /// An older reading of Claude's limits says nothing: the 5-hour one moves.
  static const _claudeReadingHolds = Duration(hours: 1);

  /// From here a Claude limit leaves no room for a session's work.
  static const _claudeNearlyUsedUp = 95;

  /// How far back [changes] reaches, for one who has not looked in a while.
  static const _changesKept = Duration(days: 14);

  List<ReceivedFeedback> get _openItems => [
    for (final item in feedback ?? const <ReceivedFeedback>[])
      if (item.resolvedAt == null) item,
  ];

  DashboardRoom? get room {
    if (feedback == null) return null;
    final SessionBays bays = SessionBays(
      heldForItems: _openItems.map((item) => item.bayHolder).nonNulls,
      holds: bayHolds,
    );
    final ClaudePlanLimits? claude =
        claudeLimits != null &&
            now.difference(claudeLimits!.readAt) < _claudeReadingHolds
        ? claudeLimits
        : null;
    return DashboardRoom(
      busyBays: bays.inUse,
      bayLimit: bays.limit,
      claude: claude,
      freeDiskGB: freeDiskGB,
      diskSizeGB: diskSizeGB,
      holdup: _holdupOfNewWork(bays: bays, claude: claude),
    );
  }

  /// The one thing to say holds new work: first what only the user can change,
  /// then the Mac, then what passes by itself.
  String? _holdupOfNewWork({
    required SessionBays bays,
    required ClaudePlanLimits? claude,
  }) {
    if (isIntakeClosed) return 'intake is closed';
    if (freeDiskGB case final free? when free < FactoryHold.leastFreeDiskGB) {
      return 'only ${free.floor()} GB of disk is free';
    }
    if (thermalPressure case final pressure?
        when pressure.index >= ThermalPressure.heavy.index) {
      return 'the Mac is hot';
    }
    if (isMemoryShort) return 'memory is short';
    if (claude != null) {
      if (claude.weeklyUsed >= _claudeNearlyUsedUp) {
        return "Claude's week is ${claude.weeklyUsed.round()}% used";
      }
      if (claude.sessionUsed >= _claudeNearlyUsedUp) {
        return "Claude's 5-hour limit is ${claude.sessionUsed.round()}% used";
      }
    }
    return bays.reasonNoneIsOpen();
  }

  /// Newest first: each deploy that failed and then succeeded, and each piece
  /// of feedback that shipped.
  List<DashboardChange> get changes => [
    ..._repairedDeploys,
    for (final item in feedback ?? const <ReceivedFeedback>[])
      if (item.status == FeedbackStatus.resolved && item.shippedAt != null)
        if (item.resolvedAt case final resolvedAt?
            when now.difference(resolvedAt) <= _changesKept)
          DashboardChange(
            title: item.changeSummary ?? item.listName,
            at: resolvedAt,
            feedbackId: item.id,
            isUnderTheHood: !item.hasAfterScreenshot && !item.isCampaignUpdate,
          ),
  ].sorted((left, right) => right.at.compareTo(left.at));

  /// The newest repair of each app and platform whose latest deploy did not
  /// fail: a failure still standing is an alert instead.
  Iterable<DashboardChange> get _repairedDeploys {
    final Map<(String, String), DeployRunRecord> unrepaired = {};
    final Map<(String, String), DashboardChange> repairs = {};
    for (final deploy in deploys.reversed) {
      final (String, String) target = (deploy.projectId, deploy.platform.name);
      if (deploy.outcome == DeployOutcome.failed) {
        unrepaired[target] = deploy;
        repairs.remove(target);
        continue;
      }
      if (deploy.outcome != DeployOutcome.succeeded &&
          deploy.outcome != DeployOutcome.unchanged) {
        continue;
      }
      final DeployRunRecord? failed = unrepaired.remove(target);
      if (failed == null) continue;
      final DateTime repairedAt = deploy.finishedAt ?? deploy.startedAt;
      if (now.difference(repairedAt) > _changesKept) continue;
      repairs[target] = DashboardChange(
        title: '${deploy.appName} ${deploy.platform.label} install',
        at: repairedAt,
        failedAt: failed.finishedAt ?? failed.startedAt,
        failure: failed.failure?.reason,
      );
    }
    return repairs.values;
  }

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
      if (linkOutage case final outage?)
        DashboardAlert(
          cause: 'mac-link',
          kind: AlertKind.failed,
          title: 'Link to the home server',
          detail: outage.reason,
          grain: DashboardGrain.mac,
          since: outage.since,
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
    for (final item in _openItems) {
      if (!item.status.isAtWork) continue;
      itemsListed.add(item.id.substring(0, 8));
      sessions.add(
        DashboardSession(
          name: item.listName,
          state: _isAsking(item)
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
            !itemsListed.contains(agent.feedbackIdStart) &&
            !_isAnswered(agent))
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

  /// A question outlasts its session's process. A permission prompt does not,
  /// and only the agent's state tells of it.
  bool _isAsking(ReceivedFeedback item) =>
      item.answerWait == AnswerWait.user ||
      item.questionAskedAt != null ||
      (item.status.isAtWork &&
          _agentOf(item)?.state == AgentState.waitingForAnswer);

  /// Its dialog stays open until it has a bay, and then closes by itself.
  bool _isAnswered(AgentWork agent) => _openItems.any(
    (item) =>
        item.answerWait == AnswerWait.bay &&
        item.id.substring(0, 8) == agent.feedbackIdStart,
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
    for (final item in _openItems) {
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
    for (final item in _openItems) {
      final bool isAsking = _isAsking(item);
      final DateTime? askedAt =
          item.questionAskedAt ?? _agentOf(item)?.stateSince;
      if (!item.status.needsUser && !isAsking) continue;
      itemIdStarts.add(item.id.substring(0, 8));
      yield DashboardAlert(
        cause: 'item:${item.id}',
        kind: AlertKind.needsYou,
        title: isAsking ? 'Question' : item.status.needsUserLabel!,
        detail: item.listName,
        since: isAsking ? askedAt : item.progress?.updatedAt,
        // A new question, or a new thing it waits for, is a new happening.
        occurrence: isAsking
            ? askedAt?.toUtc().toIso8601String() ?? ''
            : item.status.name,
        grain: DashboardGrain.agents,
        evidence: AlertEvidence.feedback,
        feedbackId: item.id,
      );
    }
    for (final agent in agents) {
      if (agent.state != AgentState.waitingForAnswer ||
          itemIdStarts.contains(agent.feedbackIdStart) ||
          _isAnswered(agent)) {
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
      final ReceivedFeedback item = _openItems.firstWhere(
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
