import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:ethan_sync/ethan_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/agents/agent_work.dart';
import 'package:workbench/backups/backup_report.dart';
import 'package:workbench/backups/postgres_dump.dart';
import 'package:workbench/backups/sync_database_backup.dart';
import 'package:workbench/checks/slow_checks.dart';
import 'package:workbench/dashboard/dashboard_alerts.dart';
import 'package:workbench/dashboard/dashboard_report.dart';
import 'package:workbench/deploy/deploy.dart';
import 'package:workbench/deploy/deploy_failure.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy_run_record.dart';
import 'package:workbench/deploy/deploy_trigger.dart';
import 'package:workbench/deploy/deployed_changes.dart';
import 'package:workbench/feedback/feedback_status.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/run/local_run_registry.dart';

import '../support/feedback_service_sample.dart';
import '../support/projects_screen_sample.dart';

/// Everything the app reads in a journey: sample data, and a record of what
/// the task did to it. A busy day: one deploy failed and was repaired, one
/// failed and was not, a session waits for an answer, a feedback item waits
/// for another, and health has no backup.
class JourneyWorld._(final SampleCheckouts _checkouts) {
  /// What was asked of the Mac and the services, one line each.
  final List<String> effects = [];

  final LocalRunRegistry runRegistry = SampleFleetActivity.runRegistry();

  late final FeedbackService feedbackService = sampleFeedbackService(
    received: _feedback,
    questions: [_sleepChartQuestion],
    onFeedbackSent: (sent) {
      final body = jsonDecode(sent.body) as Map<String, dynamic>;
      effects.add(
        'feedback sent: ${body['message']}'
        '${body['screenshotPngBase64'] == null ? '' : ' [with screenshot]'}',
      );
    },
  );

  static Future<JourneyWorld> named(WidgetTester tester, String name) async {
    if (name != 'busy_day') throw ArgumentError('No world named $name');
    final SampleCheckouts checkouts = (await tester.runAsync(
      SampleCheckouts.create,
    ))!;
    addTearDown(checkouts.delete);
    return JourneyWorld._(checkouts);
  }

  DeployTrigger trigger({required bool isPhone}) => sampleDeployTrigger(
    [
      for (final project in _checkouts.projects)
        // As the ledger would say it of the history below.
        project.projectId == 'weather'
            ? project.copyWith(failedDeploys: {DeployPlatform.ios})
            : project,
    ],
    onPhone: isPhone,
    activeJob: SampleFleetActivity.ongoingDeploy(),
    deployQueue: SampleFleetActivity.deployQueue(),
    deployHistory: _deployHistory(),
    backupReport: _backupReport(),
    openAgents: _openAgents(),
    fetchDashboard: () async => _dashboard(),
    slowChecks: const SlowChecks(
      ranked: [
        SlowTestFile(
          project: 'workbench',
          file: 'test/feedback_screen_test.dart',
          typicalRun: Duration(seconds: 92),
          slowestTest: 'a long conversation keeps its place',
          slowestTestRun: Duration(seconds: 11),
          weekTotal: Duration(hours: 5, minutes: 40),
        ),
        SlowTestFile(
          project: 'finances',
          file: 'test/projection_chart_test.dart',
          typicalRun: Duration(seconds: 21),
          slowestTest: null,
          slowestTestRun: Duration(seconds: 4),
          weekTotal: Duration(minutes: 31),
        ),
      ],
      costliestSuite: null,
      loadAverage: 3,
      coreCount: 8,
      testRunsNow: 1,
    ),
    startDeploy: ({required String projectId, required Deploy deploy}) async {
      effects.add(
        'deploy $projectId ${deploy.platform.name} '
        'force=${deploy.force} reusesBuild=${deploy.stagedFromJobId != null}',
      );
      return DeployJob(
        jobId: 'job-new-$projectId',
        projectId: projectId,
        projectName: projectId,
        platform: deploy.platform,
        force: deploy.force,
        status: DeployJobStatus.waiting,
        log: '',
        createdAt: clock.now(),
      );
    },
  );

  /// Decided from this world's records, as the daemon decides it from its own.
  DashboardReport _dashboard() {
    final circumstances = DashboardCircumstances(
      now: clock.now(),
      feedback: _feedback,
      agents: _openAgents().agents,
      deploys: _deployHistory(),
      backups: _backupReport(),
      freeDiskGB: 212,
    );
    return DashboardReport(
      readAt: clock.now(),
      alerts: circumstances.alerts,
      series: const [],
      sessions: circumstances.sessions,
      room: circumstances.room,
      changes: circumstances.changes,
    );
  }

  DeployRunRecord _run(
    String projectId,
    Duration ago, {
    DeployPlatform platform = DeployPlatform.ios,
    String? batchId,
    String? failureReason,
    List<String> changes = const [],
  }) {
    final DateTime startedAt = clock.now().subtract(ago);
    return DeployRunRecord(
      runId: 'run-$projectId-${ago.inMinutes}',
      projectId: projectId,
      projectName: projectId,
      platform: platform,
      force: false,
      status: failureReason == null
          ? DeployJobStatus.succeeded
          : DeployJobStatus.failed,
      startedAt: startedAt,
      finishedAt: startedAt.add(const Duration(minutes: 4)),
      batchId: batchId,
      exitCode: failureReason == null ? 0 : 1,
      failure: failureReason == null
          ? null
          : DeployFailure(
              step: DeployFailureStep.install,
              reason: failureReason,
            ),
      changes: changes.isEmpty
          ? null
          : DeployedChanges(
              sessions: const [],
              otherFileCount: 0,
              otherCommits: [
                for (final subject in changes)
                  CommittedChange(subject: subject, fileCount: 2),
              ],
            ),
    );
  }

  /// Newest first.
  List<DeployRunRecord> _deployHistory() => [
    _run(
      'workouts',
      const Duration(hours: 2),
      changes: ['Keep the rest timer running with the screen locked'],
    ),
    _run(
      'weather',
      const Duration(hours: 5),
      failureReason: 'The iPhone is locked',
    ),
    _run('books', const Duration(hours: 22), batchId: 'evening'),
    _run(
      'books',
      const Duration(hours: 22, minutes: 10),
      batchId: 'evening',
      failureReason: 'The connection to the iPhone timed out',
    ),
    _run('stocks', const Duration(hours: 22, minutes: 20), batchId: 'evening'),
    _run('finances', const Duration(days: 1, hours: 3)),
    _run('finances', const Duration(days: 2)),
    _run('finances', const Duration(days: 3)),
  ];

  BackupReport _backupReport() => BackupReport(
    apps: [
      for (final project in _checkouts.projects)
        if (project.syncDatabaseBackup case final SyncDatabaseBackup backup)
          AppBackup(
            database: backup,
            tables: const [
              DumpedTable(name: 'entries', rowCount: 4200, byteCount: 880000),
            ],
          ),
    ],
  );

  OpenAgents _openAgents() => OpenAgents(
    agents: [
      AgentWork(
        sessionId: '44444444-4444-4444-4444-444444444444',
        name: 'Fix sleep chart',
        state: AgentState.waitingForAnswer,
        stateSince: clock.now().subtract(const Duration(minutes: 47)),
        changedFiles: const ['health/lib/sleep/sleep_chart.dart'],
      ),
      AgentWork(
        sessionId: '55555555-5555-5555-5555-555555555555',
        name: 'Redesign accounts',
        state: AgentState.working,
        stateSince: clock.now().subtract(const Duration(minutes: 12)),
        changedFiles: const ['finances/lib/accounts/account_list.dart'],
      ),
    ],
  );

  Map<String, Object?> get _sleepChartQuestion => {
    'sessionId': '44444444-4444-4444-4444-444444444444',
    'id': 'question-sleep',
    'title': 'Fix sleep chart',
    'askedAt': clock
        .now()
        .subtract(const Duration(minutes: 47))
        .toUtc()
        .toIso8601String(),
    'context': '',
    'questions': [
      {
        'question': 'Should naps count toward the nightly total?',
        'header': 'Naps',
        'multiSelect': false,
        'options': [
          {'label': 'Count them', 'description': 'One total a day'},
          {'label': 'Keep apart', 'description': 'A separate bar'},
        ],
      },
    ],
  };

  ReceivedFeedback _item(
    String id,
    String app,
    String message, {
    required FeedbackStatus status,
    required Duration sentAgo,
    String? changeSummary,
    Duration? resolvedAgo,
    FeedbackBlock? block,
  }) => ReceivedFeedback(
    id: id,
    app: app,
    message: message,
    sentAt: clock.now().subtract(sentAgo),
    platform: 'ios',
    status: status,
    hasScreenshot: false,
    changeSummary: changeSummary,
    resolution: changeSummary,
    resolvedAt: resolvedAgo == null ? null : clock.now().subtract(resolvedAgo),
    block: block,
    shippedAt: resolvedAgo == null ? null : clock.now().subtract(resolvedAgo),
    hasAfterScreenshot: resolvedAgo != null,
  );

  late final List<ReceivedFeedback> _feedback = [
    _item(
      '1a2b3c4d-0000-0000-0000-000000000001',
      'workouts',
      'Sync finished workouts to the watch',
      status: FeedbackStatus.working,
      sentAgo: const Duration(hours: 6),
    ),
    _item(
      '2b3c4d5e-0000-0000-0000-000000000002',
      'workouts',
      'Show the rest timer on the watch',
      status: FeedbackStatus.blocked,
      sentAgo: const Duration(hours: 4),
      block: const FeedbackBlock(
        blockerId: '1a2b3c4d-0000-0000-0000-000000000001',
        isAwaitingReview: false,
        aheadCount: 0,
      ),
    ),
    _item(
      '3c4d5e6f-0000-0000-0000-000000000003',
      'finances',
      'The totals row scrolls away',
      status: FeedbackStatus.resolved,
      sentAgo: const Duration(days: 2),
      resolvedAgo: const Duration(hours: 8),
      changeSummary: 'Pinned the totals row under the list.',
    ),
    _item(
      '4d5e6f70-0000-0000-0000-000000000004',
      'books',
      'Let me sort by date finished',
      status: FeedbackStatus.resolved,
      sentAgo: const Duration(days: 2),
      resolvedAgo: const Duration(hours: 10),
      changeSummary: 'Books can now be sorted by date finished.',
    ),
  ];
}
