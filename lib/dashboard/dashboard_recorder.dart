import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:ethan_utils/headless.dart';
import 'package:path/path.dart' as path;

import '../deploy/deploy_platform.dart';
import '../agents/agent_work.dart';
import '../backups/backup_report.dart';
import '../checks/test_run_log.dart';
import '../checks/timed_test_run_record.dart';
import '../deploy/deploy_run_record.dart';
import '../session_bays/bay_hold.dart';
import '../factory/factory_hold.dart';
import '../factory/factory_report.dart';
import '../feedback/received_feedback.dart';
import '../mac_link/mac_link_outage.dart';
import '../power/mac_power_reading.dart';
import '../projects/workbench_project.dart';
import '../release_train/mac_load.dart';
import '../release_train/recorded_train.dart';
import '../claude_limits/claude_plan_limits.dart';
import 'dashboard_alerts.dart';
import 'dashboard_history.dart';
import 'dashboard_report.dart';
import 'install_time_split.dart';
import 'installed_app_readings.dart';

const _log = ELogger('DashboardRecorder');

/// Records a figure of every [DashboardMeasure] and answers what the Dashboard
/// shows. Plain code over records that already exist: no model runs for it.
class DashboardRecorder({
  required final DashboardHistory history,

  /// `dashboard_limits.json`: a limit by measure name, then by app, or `""`
  /// for one that is kept of no app. An app or factory passes a limit when its
  /// newest daily figure is above it.
  required final File limitsFile,
  required final InstalledAppReadings appReadings,
  required final Future<List<ReceivedFeedback>> Function() fetchFeedback,
  required final Future<List<DeployRunRecord>> Function() listDeploys,
  required final Future<OpenAgents> Function() fetchOpenAgents,
  required final Future<BackupReport> Function() fetchBackups,
  required final Future<List<WorkbenchProject>> Function() listProjects,
  required final TestRunLog testRunLog,
  required final List<RecordedTrain> Function() readTrains,

  /// The newest of the Mac's vitals and those before it.
  required final List<MachineReading> Function(DateTime now) readVitals,
  required final MacPowerReading Function() readPower,
  final FactoryHold? hold,
  final Future<({double totalGB, double freeGB})> Function()? readDisk,
  final ClaudePlanLimits? Function()? readClaudeLimits,
  final Future<List<BayHold>> Function()? readBayHolds,
  final MacLinkOutage? Function()? readLinkOutage,
  final MacLoad Function() readMacLoad = MacLoad.now,
  final int coreCount = 8,
}) {
  /// A report this new is answered again instead of reading everything.
  static const _reportHoldsFor = Duration(seconds: 20);
  static const _evidenceKept = 40;

  /// The records behind each series, newest first, as last read.
  Map<(DashboardMeasure, String?), List<MeasureEvidence>> _evidence = const {};
  bool _hasRecorded = false;

  /// Why the home server could not push to the phone, as it last answered.
  String? phonePushProblem;
  DashboardReport? _report;
  Future<void>? _recording;

  /// Reads the apps, the Mac and the records into [history]. Calls made while
  /// one is under way share it.
  Future<void> record(DateTime now) =>
      _recording ??= _record(now).whenComplete(() => _recording = null);

  Future<void> _record(DateTime now) async {
    final Map<String, String> apps = {
      for (final WorkbenchProject project
          in await _orElse<List<WorkbenchProject>>(
            'the projects',
            listProjects,
            const [],
          ))
        if (project.supports(DeployPlatform.macos))
          '${project.name}.app': project.appName,
    };
    final List<MeasureObservation> readings = [
      ...await appReadings.running(apps, now),
      for (final reading in readVitals(now)) ..._machineObservations(reading),
    ];
    // Measuring every bundle is dear, and a size changes only with a deploy.
    final String today = now.toIso8601String().substring(0, 10);
    final bool hasSizesToday = history.seriesKept.any(
      (series) =>
          series.measure == DashboardMeasure.appSize &&
          history
                  .days(series.measure, series.subject)
                  .lastOrNull
                  ?.start
                  .toIso8601String()
                  .startsWith(today) ==
              true,
    );
    if (!hasSizesToday) readings.addAll(await appReadings.sizes(apps, now));
    history.addReadings(readings);

    final List<MeasureObservation> launches = appReadings.launches(apps);
    final List<ReceivedFeedback> feedback = await _orElse(
      'the feedback',
      fetchFeedback,
      const [],
    );
    final List<MeasureObservation> items = _itemObservations(feedback);
    // The log keeps a week, so only the days inside it are whole.
    final DateTime weekStart = DateTime(now.year, now.month, now.day - 6);
    final List<TimedTestRun> testRuns = await testRunLog.runsSince(weekStart);
    final List<MeasureObservation> tests = _testObservations(testRuns);
    final List<MeasureObservation> installTimes = [
      for (final item in feedback)
        for (final MapEntry(key: part, value: length) in InstallTimeSplit.of(
          item,
          testRuns,
        ).entries)
          MeasureObservation(
            measure: DashboardMeasure.installTimePart,
            subject: part.name,
            at: item.resolvedAt!.toLocal(),
            value: length.inSeconds / 60,
          ),
    ];
    final List<MeasureObservation> trains = [
      for (final train in readTrains())
        MeasureObservation(
          measure: DashboardMeasure.trainTime,
          at: train.startedAt.toLocal(),
          value: train.length.inSeconds / 60,
          label: 'Train of ${train.itemIdStarts.length} items',
        ),
    ];
    final List<DeployRunRecord> deploys = await _orElse(
      'the deploys',
      listDeploys,
      const [],
    );
    final List<MeasureObservation> deployOutcomes = [
      for (final deploy in deploys)
        if (deploy.outcome != DeployOutcome.ongoing &&
            deploy.outcome != DeployOutcome.unknown)
          for (final (measure, outcome) in const [
            (DashboardMeasure.deployFailures, DeployOutcome.failed),
            (DashboardMeasure.deploysWorked, DeployOutcome.succeeded),
          ])
            MeasureObservation(
              measure: measure,
              at: deploy.startedAt.toLocal(),
              value: deploy.outcome == outcome ? 1 : 0,
              label: '${deploy.appName} ${deploy.platform.label}',
            ),
    ];
    final DateTime everything = DateTime(0);
    history
      ..replaceFromRecords(launches, completeFrom: everything)
      ..replaceFromRecords(items, completeFrom: everything)
      ..replaceFromRecords(tests, completeFrom: weekStart)
      ..replaceFromRecords(installTimes, completeFrom: weekStart)
      ..replaceFromRecords(trains, completeFrom: everything)
      ..replaceFromRecords(
        deployOutcomes,
        // A full page cuts its oldest day in half.
        completeFrom: deploys.length < DeployRunRecord.historyPageSize
            ? everything
            : _dayAfter(deploys.last.startedAt.toLocal()),
      )
      ..save(now);

    _evidence =
        groupBy([
          ...launches,
          ...items,
          ...tests,
          ...trains,
          ...deployOutcomes.where((observation) => observation.value > 0),
        ], (observation) => (observation.measure, observation.subject)).map(
          (series, observations) => MapEntry(series, [
            for (final observation
                in observations
                    .sortedBy((observation) => observation.at)
                    .reversed
                    .take(_evidenceKept))
              MeasureEvidence(
                at: observation.at,
                label: observation.label,
                value: observation.value,
                feedbackId: observation.feedbackId,
              ),
          ]),
        );
    _hasRecorded = true;
    _report = null;
  }

  /// What the Dashboard shows at [now], recording first if nothing has been.
  Future<DashboardReport> report(DateTime now) async {
    if (_report case final report?
        when now.difference(report.readAt) < _reportHoldsFor) {
      return report;
    }
    if (!_hasRecorded) await record(now);

    final Map<String, String> silent = {};
    Future<T?> heard<T>(String reporter, Future<T> Function() read) async {
      try {
        return await read();
      } on Exception catch (error) {
        silent[reporter] = '$error'.split('\n').first;
        return null;
      }
    }

    final (feedback, deploys, agents, backups) = await (
      heard('The feedback service is not answering', fetchFeedback),
      heard('Deploy history cannot be read', listDeploys),
      heard('Sessions cannot be read', fetchOpenAgents),
      heard('Backups cannot be read', fetchBackups),
    ).wait;
    if (agents?.recordingProblem case final problem?) {
      silent['Session changes are not being recorded'] = problem;
    }
    final MacPowerReading power = readPower();
    if (power.unavailableReason case final reason?) {
      silent['Chip power and heat are not being read'] = reason;
    }
    final disk = await readDisk?.call();
    final Map<String, dynamic> limits = limitsFile.existsSync()
        ? jsonDecode(limitsFile.readAsStringSync()) as Map<String, dynamic>
        : const {};

    final List<MeasureSeries> series = [
      for (final (:measure, :subject) in history.seriesKept)
        MeasureSeries(
          measure: measure,
          subject: subject,
          hours: history.hours(measure, subject),
          days: history.days(measure, subject),
          limit:
              ((limits[measure.name] as Map<String, dynamic>?)?[subject ?? '']
                      as num?)
                  ?.toDouble(),
          evidence: _evidence[(measure, subject)] ?? const [],
        ),
    ];
    final circumstances = DashboardCircumstances(
      now: now,
      feedback: feedback,
      agents: agents?.agents ?? const [],
      deploys: deploys ?? const [],
      backups: backups,
      isIntakeClosed: hold?.isPaused ?? false,
      freeDiskGB: disk?.freeGB,
      diskSizeGB: disk?.totalGB,
      isMemoryShort: readMacLoad().isMemoryShort,
      thermalPressure: power.thermalPressure,
      claudeLimits: readClaudeLimits?.call(),
      bayHolds: await readBayHolds?.call() ?? const [],
      silentReporters: silent,
      series: series,
      phonePushProblem: phonePushProblem,
      linkOutage: readLinkOutage?.call(),
    );
    return _report = DashboardReport(
      readAt: now,
      alerts: circumstances.alerts,
      series: series,
      sessions: circumstances.sessions,
      room: circumstances.room,
      changes: circumstances.changes,
      unreadCauseStarts: [
        if (feedback == null) ...['shipment:', 'item:', 'stuck:'],
        if (deploys == null) 'deploy:',
        if (agents == null) 'session:',
        if (backups == null) 'backup:',
      ],
    );
  }

  static DateTime _dayAfter(DateTime at) =>
      DateTime(at.year, at.month, at.day + 1);

  static Future<T> _orElse<T>(
    String what,
    Future<T> Function() read,
    T fallback,
  ) async {
    try {
      return await read();
    } on Exception catch (error, stackTrace) {
      _log.warn('Could not read $what', error, stackTrace);
      return fallback;
    }
  }

  List<MeasureObservation> _machineObservations(MachineReading reading) {
    MeasureObservation observed(DashboardMeasure measure, double value) =>
        MeasureObservation(measure: measure, at: reading.at, value: value);
    return [
      observed(DashboardMeasure.processor, reading.load * 100 / coreCount),
      observed(DashboardMeasure.memoryUsed, reading.memoryUsedGB),
      observed(DashboardMeasure.swap, reading.swapUsedGB),
      observed(DashboardMeasure.freeDisk, reading.freeDiskGB),
    ];
  }

  static List<MeasureObservation> _itemObservations(
    List<ReceivedFeedback> feedback,
  ) => [
    for (final item in feedback) ...[
      for (final session in item.sessionTokens)
        MeasureObservation(
          measure: DashboardMeasure.tokensUsed,
          subject: item.app,
          // When it began, which never changes as its count grows.
          at: session.startedAt.toLocal(),
          value: session.total / 1e6,
          label: item.listName,
          feedbackId: item.id,
        ),
      if (item.resolvedAt case final resolvedAt?
          when item.shippedAt != null) ...[
        MeasureObservation(
          measure: DashboardMeasure.messageToInstalled,
          at: resolvedAt.toLocal(),
          value: resolvedAt.difference(item.sentAt).inSeconds / 60,
          label: item.listName,
          feedbackId: item.id,
        ),
        if (item.sessionTokens.isNotEmpty)
          MeasureObservation(
            measure: DashboardMeasure.tokensPerItem,
            at: resolvedAt.toLocal(),
            value: item.sessionTokens.map((session) => session.total).sum / 1e6,
            label: item.listName,
            feedbackId: item.id,
          ),
      ],
    ],
  ];

  static List<MeasureObservation> _testObservations(
    List<TimedTestRun> runs,
  ) => [
    for (final run in runs) ...[
      MeasureObservation(
        measure: DashboardMeasure.testTime,
        subject: path.basename(run.project),
        at: run.endedAt,
        value: run.endedAt.difference(run.startedAt).inMilliseconds / 3600000,
        label: path.basename(run.project),
      ),
      MeasureObservation(
        measure: DashboardMeasure.testQueueWait,
        at: run.endedAt,
        value: run.waited.inMilliseconds / 1000,
        label: path.basename(run.project),
      ),
    ],
  ];
}
