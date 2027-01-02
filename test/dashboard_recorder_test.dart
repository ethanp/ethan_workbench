import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/agents/agent_work.dart';
import 'package:workbench/backups/backup_report.dart';
import 'package:workbench/checks/test_run_log.dart';
import 'package:workbench/dashboard/dashboard_history.dart';
import 'package:workbench/dashboard/dashboard_recorder.dart';
import 'package:workbench/dashboard/dashboard_report.dart';
import 'package:workbench/checks/timed_test_run_record.dart';
import 'package:workbench/dashboard/install_time_split.dart';
import 'package:workbench/dashboard/installed_app_readings.dart';
import 'package:workbench/feedback/feedback_review.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy_run_record.dart';
import 'package:workbench/factory/factory_report.dart';
import 'package:workbench/feedback/feedback_status.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/feedback/session_progress.dart';
import 'package:workbench/mac_link/mac_link_outage.dart';
import 'package:workbench/power/mac_power_reading.dart';
import 'package:workbench/projects/workbench_project.dart';
import 'package:workbench/release_train/mac_load.dart';

void main() {
  final now = DateTime(2027, 1, 10, 15);
  late Directory scratch;

  /// What the sources answer, which each test changes.
  late List<DeployRunRecord> deploys;
  late List<ReceivedFeedback> feedback;
  late bool isFeedbackReachable;
  late double launchSeconds;
  MacLinkOutage? linkOutage;
  late List<WorkbenchProject> projects;
  late _LaunchNotesOnly appReadings;

  setUp(() {
    scratch = Directory.systemTemp.createTempSync('dashboard');
    deploys = [];
    feedback = [];
    isFeedbackReachable = true;
    launchSeconds = 1;
    projects = [];
  });
  tearDown(() => scratch.deleteSync(recursive: true));

  DeployRunRecord deploy(String runId, DeployJobStatus status, DateTime at) =>
      DeployRunRecord(
        runId: runId,
        projectId: 'books',
        projectName: 'books',
        platform: DeployPlatform.ios,
        force: false,
        status: status,
        startedAt: at,
        finishedAt: at,
        stageDurations: const {
          'checking': Duration(seconds: 1),
          'installing': Duration(seconds: 9),
        },
      );

  DashboardRecorder recorder() {
    File(path.join(scratch.path, 'limits.json'))
        .writeAsStringSync('{"appStartup": {"workouts": 1.5}}');
    File(path.join(scratch.path, 'Workouts.jsonl')).writeAsStringSync(
      '{"at":${now.millisecondsSinceEpoch},"ms":${(launchSeconds * 1000).round()}}\n',
    );
    return DashboardRecorder(
      history: DashboardHistory(File(path.join(scratch.path, 'history.json'))),
      limitsFile: File(path.join(scratch.path, 'limits.json')),
      appReadings: appReadings = _LaunchNotesOnly(scratch.path),
      fetchFeedback: () async => isFeedbackReachable
          ? feedback
          : throw const SocketException('no route'),
      listDeploys: () async => deploys,
      fetchOpenAgents: () async => const OpenAgents(agents: []),
      fetchBackups: () async => const BackupReport(apps: []),
      listProjects: () async => projects,
      testRunLog: TestRunLog(Directory(path.join(scratch.path, 'tests'))),
      readTrains: () => [],
      readVitals: (_) => [
        MachineReading(
          at: now,
          load: 4,
          memoryUsedGB: 9,
          swapUsedGB: 0,
          freeDiskGB: 100,
        ),
      ],
      readPower: () => const MacPowerReading(),
      readLinkOutage: () => linkOutage,
      readMacLoad: () =>
          const MacLoad(oneMinute: 1, cores: 8, memoryPressure: 1),
    );
  }

  Future<DashboardReport> reportAt(DateTime at) =>
      withClock(Clock.fixed(at), () => recorder().report(at));

  ReceivedFeedback working({
    required DateTime stepStartedAt,
    DateTime? questionAskedAt,
  }) => ReceivedFeedback(
    id: 'abcdef00-0000-0000-0000-000000000000',
    app: 'books',
    message: 'Make it quicker',
    sentAt: now.subtract(const Duration(hours: 2)),
    platform: 'ios',
    status: FeedbackStatus.working,
    hasScreenshot: false,
    questionAskedAt: questionAskedAt,
    progress: FeedbackProgress(
      step: 'Running tests',
      updatedAt: stepStartedAt,
      stepStartedAt: stepStartedAt,
    ),
  );

  test('the Mac apps among the projects are the ones measured', () async {
    projects = [
      for (final platform in DeployPlatform.values)
        WorkbenchProject(
          projectId: platform.name,
          name: '${platform.name}_app',
          path: scratch.path,
          platforms: {platform},
        ),
    ];

    await reportAt(now);

    expect(appReadings.measuredApps, {'macos_app.app': 'macos_app'});
  });

  test('a quiet fleet raises no alert', () async {
    final DashboardReport report = await reportAt(now);

    expect(report.alerts, isEmpty);
  });

  test('a failed deploy raises one alert until a later one succeeds', () async {
    final DateTime hourAgo = now.subtract(const Duration(hours: 1));
    deploys = [
      deploy('b', DeployJobStatus.failed, hourAgo),
      deploy('a', DeployJobStatus.failed, hourAgo),
    ];
    final DashboardReport failing = await reportAt(now);
    expect(failing.alerts.single.kind, AlertKind.failed);

    deploys = [deploy('c', DeployJobStatus.succeeded, now), ...deploys];
    expect((await reportAt(now)).alerts, isEmpty);
  });

  test('a stuck session raises one alert until it moves', () async {
    feedback = [
      working(stepStartedAt: now.subtract(const Duration(minutes: 40))),
    ];
    final DashboardReport stuck = await reportAt(now);
    expect(stuck.alerts.single.kind, AlertKind.stuck);
    expect(stuck.sessionCount('stuck'), 1);

    feedback = [working(stepStartedAt: now)];
    expect((await reportAt(now)).alerts, isEmpty);
  });

  test(
    'a question whose session is gone still needs you, and is not stuck',
    () async {
      final DateTime askedAt = now.subtract(const Duration(hours: 30));
      feedback = [working(stepStartedAt: askedAt, questionAskedAt: askedAt)];

      final DashboardAlert alert = (await reportAt(now)).alerts.single;

      expect([alert.kind, alert.title], [AlertKind.needsYou, 'Question']);
      expect(alert.since, askedAt);
    },
  );

  test('a passed limit raises one alert until back under it', () async {
    launchSeconds = 1.9;
    final DashboardReport over = await reportAt(now);
    expect(over.alerts.single.kind, AlertKind.overLimit);
    expect(over.alerts.single.detail, '1.90 s, limit 1.50 s');

    launchSeconds = 1.2;
    expect((await reportAt(now)).alerts, isEmpty);
  });

  test('a silent reporter raises one alert until it answers', () async {
    isFeedbackReachable = false;
    final DashboardReport blind = await reportAt(now);
    expect(blind.alerts.single.kind, AlertKind.blind);

    isFeedbackReachable = true;
    expect((await reportAt(now)).alerts, isEmpty);
  });

  test(
    'a link down for minutes raises one red alert until it is back',
    () async {
      linkOutage = MacLinkOutage(
        since: now.subtract(const Duration(minutes: 20)),
        reason: 'Tailscale is off on this Mac.',
      );
      final DashboardAlert alert = (await reportAt(now)).alerts.single;
      expect(alert.kind.isRed, isTrue);
      expect(alert.detail, 'Tailscale is off on this Mac.');

      linkOutage = null;
      expect((await reportAt(now)).alerts, isEmpty);
    },
  );

  test('daily figures match their records and outlast them', () async {
    final DateTime yesterday = now.subtract(const Duration(days: 1));
    deploys = [
      deploy('b', DeployJobStatus.failed, yesterday),
      deploy('a', DeployJobStatus.succeeded, yesterday),
    ];
    await reportAt(now);
    deploys = [];
    final DashboardReport report = await reportAt(now);

    double latest(DashboardMeasure measure) =>
        report.series.singleWhere((each) => each.measure == measure).latest!;
    expect(latest(DashboardMeasure.deployFailures), 1);
    expect(latest(DashboardMeasure.deploysWorked), 1);
    expect(latest(DashboardMeasure.processor), 50);
    // The same reading offered twice is counted once.
    expect(latest(DashboardMeasure.memoryUsed), 9);
    expect(latest(DashboardMeasure.appStartup), 1);
    expect(DashboardReport.fromJson(report.toJson()).toJson(), report.toJson());
  });

  test('tokens count on the day their session began, by app', () async {
    final DateTime yesterday = now.subtract(const Duration(days: 1));
    ReceivedFeedback shipped(List<SessionTokens> sessions) => ReceivedFeedback(
      id: 'abcdef00-0000-0000-0000-000000000000',
      app: 'books',
      message: 'Make it quicker',
      sentAt: yesterday,
      startedAt: yesterday,
      shippedAt: now,
      resolvedAt: now,
      platform: 'ios',
      status: FeedbackStatus.resolved,
      hasScreenshot: false,
      sessionTokens: sessions,
    );
    SessionTokens used(DateTime startedAt, int total) =>
        SessionTokens(startedAt: startedAt, total: total);

    feedback = [
      shipped([used(yesterday, 1000000), used(now, 500000)]),
    ];
    await reportAt(now);
    // The count of a session at work grows, and is not added twice.
    feedback = [
      shipped([used(yesterday, 1000000), used(now, 2000000)]),
    ];
    final DashboardReport report = await reportAt(now);

    final MeasureSeries byDay = report
        .seriesFor(DashboardMeasure.tokensUsed)
        .single;
    expect(byDay.subject, 'books');
    expect([for (final day in byDay.days) day.value], [1, 2]);
    expect(report.seriesFor(DashboardMeasure.tokensPerItem).single.latest, 3);
  });

  test('the minutes to installed add up, and none counts twice', () {
    DateTime at(int minutes) => now.add(Duration(minutes: minutes));
    final item = ReceivedFeedback(
      id: 'abcdef00-0000-0000-0000-000000000000',
      app: 'books',
      message: 'Make it quicker',
      sentAt: now,
      startedAt: at(5),
      shippedAt: at(40),
      resolvedAt: at(47),
      platform: 'ios',
      status: FeedbackStatus.resolved,
      hasScreenshot: false,
      reviews: [
        FeedbackReview(
          id: 'review',
          kind: FeedbackReviewKind.design,
          askedAt: at(10),
          answeredAt: at(20),
          prose: '',
          designs: const [],
          pictures: const [],
        ),
      ],
    );
    TimedTestRun run(
      int from,
      int to, {
      String feedbackId = 'abcdef00',
      int waited = 0,
      bool isForTrain = false,
    }) => TimedTestRun(
      project: 'books',
      startedAt: at(from),
      endedAt: at(to),
      waited: Duration(minutes: waited),
      isWholeSuite: false,
      files: const [],
      load: null,
      memoryPressure: null,
      feedbackIds: [feedbackId],
      isForTrain: isForTrain,
    );

    final Map<InstallTimePart, Duration> split = InstallTimeSplit.of(item, [
      // Half of it while a review waited.
      run(18, 22),
      // Side by side, the first after 2 minutes for a slot.
      run(30, 34, waited: 2),
      run(32, 36),
      // Still going as it shipped, another item's, and the train's.
      run(39, 44),
      run(24, 27, feedbackId: '12345678'),
      run(24, 27, isForTrain: true),
    ]);

    expect(
      {for (final part in split.entries) part.key: part.value.inMinutes},
      {
        InstallTimePart.waiting: 15,
        InstallTimePart.testing: 2 + 8 + 1,
        InstallTimePart.building: 14,
        InstallTimePart.shipping: 7,
      },
    );
  });

  test('open apps are read with the helpers in their bundles', () {
    final readings = InstalledAppReadings(startupFolder: scratch.path)
        .runningIn(
          // Installed in another case than its project is named.
          '102400  1.5 /Applications/Books.app/Contents/MacOS/Books\n'
          '102400  0.5 /Applications/Books.app/Contents/Helpers/helper\n'
          '999999  9.0 /usr/bin/other\n',
          {'books.app': 'books'},
          now,
        );

    expect(
      [for (final reading in readings) (reading.measure, reading.value)],
      [
        (DashboardMeasure.appMemory, 200.0),
        (DashboardMeasure.appProcessor, 2.0),
      ],
    );
  });
}

/// The launches a test notes, with no processes or bundles read.
class _LaunchNotesOnly(String startupFolder) extends InstalledAppReadings {
  this : super(startupFolder: startupFolder);

  /// The apps last asked to be measured, by bundle name.
  Map<String, String> measuredApps = {};

  @override
  Future<List<MeasureObservation>> running(
    Map<String, String> apps,
    DateTime now,
  ) async {
    measuredApps = apps;
    return [];
  }

  @override
  Future<List<MeasureObservation>> sizes(
    Map<String, String> apps,
    DateTime now,
  ) async => [];

  @override
  List<MeasureObservation> launches(Map<String, String> apps) =>
      super.launches({'Workouts.app': 'workouts'});
}
