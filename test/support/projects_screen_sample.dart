import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/dashboard/dashboard_report.dart';
import 'package:workbench/hand_over/held_checkout.dart';
import 'package:workbench/factory/factory_report.dart';
import 'package:workbench/factory/factory_timeline_record.dart';
import 'package:workbench/idle_cycle/idle_cycles_status.dart';
import 'package:workbench/agents/agent_change_log.dart';
import 'package:workbench/agents/agent_work.dart';
import 'package:workbench/agents/agents_at_work.dart';
import 'package:workbench/agents/deploy_requests.dart';
import 'package:workbench/agents/change_hook_check.dart';
import 'package:workbench/agents/open_agent_sessions.dart';
import 'package:workbench/backups/backup_report.dart';
import 'package:workbench/build/build_requester.dart';
import 'package:workbench/checks/slow_checks.dart';
import 'package:workbench/commit/uncommitted_change_counts.dart';
import 'package:workbench/commit/uncommitted_changes_cache.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/deploy_queue.dart';
import 'package:workbench/deploy/deploy_run_record.dart';
import 'package:workbench/deploy/deploy_trigger.dart';
import 'package:workbench/line_age/line_age_analyzer.dart';
import 'package:workbench/line_age/line_age_cache.dart';
import 'package:workbench/line_age/line_age_report.dart';
import 'package:workbench/line_age/project_source_git_state.dart';
import 'package:workbench/line_age/user_code.dart';
import 'package:workbench/projects/checkout_source_repos.dart';
import 'package:workbench/projects/source_changes_progress.dart';
import 'package:workbench/projects/project_app_icon_tile.dart';
import 'package:workbench/backups/sync_database_backup.dart';
import 'package:workbench/projects/workbench_project.dart';
import 'package:workbench/run/flutter_run_device.dart';
import 'package:workbench/run/flutter_run_exception.dart';
import 'package:workbench/run/local_run_controls.dart';
import 'package:workbench/run/local_run_key.dart';
import 'package:workbench/run/local_run_registry.dart';
import 'package:workbench/run/local_run_state.dart';
import 'package:path/path.dart' as path;

/// Lines an app's working tree adds and removes versus HEAD.
class const UncommittedEdit({
  required final int added,
  required final int removed,
});

/// One app of the sample fleet, as the project list shows it: where it
/// installs, how long ago each platform was deployed and whether its source
/// changed since, and how old its newest database backup is (null: not a
/// sync app).
class const SampleApp({
  /// Path under the Flutter root; also the project id.
  required final String folder,
  final Set<DeployPlatform> platforms = const {},
  final Map<DeployPlatform, Duration> deployedAgo = const {},
  final Map<DeployPlatform, DeploySourceStatus> sourceStatus = const {},
  final Duration? backupAgo,
  final UncommittedEdit uncommitted = const UncommittedEdit(
    added: 0,
    removed: 0,
  ),
});

/// Fixture checkouts of a fleet that looks like the real one: apps on both
/// platforms, iPhone-only apps, a shared package with no platform, and a
/// monorepo whose apps install on one platform each. A `.git` folder marks
/// each repo root, since repo groups and SOURCE find roots on disk. No git
/// process runs: uncommitted +/- counts and Line age totals are stubbed.
class SampleCheckouts(final Directory flutterRoot) {
  static const apps = [
    SampleApp(
      folder: 'books',
      platforms: {DeployPlatform.ios},
      deployedAgo: {DeployPlatform.ios: Duration(hours: 7)},
      sourceStatus: {DeployPlatform.ios: DeploySourceStatus.changed},
      backupAgo: Duration(hours: 9),
      uncommitted: UncommittedEdit(added: 12, removed: 3),
    ),
    SampleApp(
      folder: 'ethan_ui',
      uncommitted: UncommittedEdit(added: 210, removed: 88),
    ),
    SampleApp(
      folder: 'finances',
      platforms: {DeployPlatform.ios, DeployPlatform.macos},
      deployedAgo: {
        DeployPlatform.ios: Duration(days: 2),
        DeployPlatform.macos: Duration(days: 3),
      },
      sourceStatus: {
        DeployPlatform.ios: DeploySourceStatus.unchanged,
        DeployPlatform.macos: DeploySourceStatus.changed,
      },
      backupAgo: Duration(hours: 9),
      uncommitted: UncommittedEdit(added: 48, removed: 20),
    ),
    SampleApp(
      folder: 'health',
      platforms: {DeployPlatform.ios},
      sourceStatus: {DeployPlatform.ios: DeploySourceStatus.neverDeployed},
      backupAgo: Duration(days: 5),
    ),
    SampleApp(
      folder: 'stocks',
      platforms: {DeployPlatform.ios, DeployPlatform.macos},
      deployedAgo: {
        DeployPlatform.ios: Duration(days: 12),
        DeployPlatform.macos: Duration(days: 12),
      },
      sourceStatus: {
        DeployPlatform.ios: DeploySourceStatus.unchanged,
        DeployPlatform.macos: DeploySourceStatus.unchanged,
      },
    ),
    SampleApp(
      folder: 'weather',
      platforms: {DeployPlatform.ios, DeployPlatform.macos},
      deployedAgo: {DeployPlatform.ios: Duration(days: 40)},
      uncommitted: UncommittedEdit(added: 3, removed: 1),
    ),
    SampleApp(
      folder: 'workbench',
      platforms: {DeployPlatform.ios, DeployPlatform.macos},
      deployedAgo: {
        DeployPlatform.ios: Duration(hours: 4),
        DeployPlatform.macos: Duration(hours: 4),
      },
      sourceStatus: {
        DeployPlatform.ios: DeploySourceStatus.changed,
        DeployPlatform.macos: DeploySourceStatus.changed,
      },
      backupAgo: Duration(hours: 9),
      uncommitted: UncommittedEdit(added: 758, removed: 2104),
    ),
    SampleApp(
      folder: 'workouts',
      platforms: {DeployPlatform.ios},
      deployedAgo: {DeployPlatform.ios: Duration(days: 33)},
      sourceStatus: {DeployPlatform.ios: DeploySourceStatus.unchanged},
      backupAgo: Duration(hours: 9),
    ),
    SampleApp(folder: 'monorepo/packages/core'),
    SampleApp(
      folder: 'monorepo/apps/ios_app',
      platforms: {DeployPlatform.ios},
      deployedAgo: {DeployPlatform.ios: Duration(days: 3)},
      sourceStatus: {DeployPlatform.ios: DeploySourceStatus.changed},
      uncommitted: UncommittedEdit(added: 31, removed: 7),
    ),
    SampleApp(
      folder: 'monorepo/apps/macos_app',
      platforms: {DeployPlatform.macos},
      sourceStatus: {DeployPlatform.macos: DeploySourceStatus.neverDeployed},
      uncommitted: UncommittedEdit(added: 6, removed: 2),
    ),
  ];

  static const _monorepoUncommitted = UncommittedEdit(added: 37, removed: 9);

  static const _lineAgeTotalByRepo = {
    'books': 10800,
    'ethan_ui': 41300,
    'finances': 31200,
    'health': 18900,
    'stocks': 8400,
    'weather': 6200,
    'workbench': 33000,
    'workouts': 24600,
    'monorepo': 52400,
  };

  /// The app's real launcher icon, for apps that have one in
  /// `test/support/app_icons/`; the rest show the placeholder tile.
  ///
  /// Read once per test file: a name's tint is sampled once for the bytes it
  /// came from, and sampling afresh took most of each test's setup.
  static final Map<String, Uint8List> _iconPngBytesByFolder = {
    for (final SampleApp app in apps)
      if (File(_iconPath(app.folder)).existsSync())
        app.folder: File(_iconPath(app.folder)).readAsBytesSync(),
  };

  static String _iconPath(String folder) =>
      path.join('test', 'support', 'app_icons', '${path.basename(folder)}.png');

  static Future<SampleCheckouts> create() async {
    final checkouts = SampleCheckouts(
      Directory(
        path.join(
          Directory.systemTemp.createTempSync('readme_checkouts_').path,
          'Flutter',
        ),
      )..createSync(),
    );
    for (final repoName in _lineAgeTotalByRepo.keys) {
      Directory(path.join(checkouts.flutterRoot.path, repoName, '.git'))
          .createSync(recursive: true);
    }
    for (final SampleApp app in apps) {
      Directory(path.join(checkouts.flutterRoot.path, app.folder))
          .createSync(recursive: true);
    }
    const stubbedGitState = ProjectSourceGitState(
      headCommit: null,
      headCommittedAt: null,
      uncommittedFileStamps: {},
    );
    LineAgeCache.instance.resetForTest(
      readGitStateOverride: (projectSource) async => stubbedGitState,
    );
    for (final MapEntry(key: repoName, value: totalLines)
        in _lineAgeTotalByRepo.entries) {
      LineAgeCache.instance.put(
        gitRoot: path.join(checkouts.flutterRoot.path, repoName),
        measured: MeasuredLineAge(
          gitState: stubbedGitState,
          countingFingerprint: UserCode.of(
            path.join(checkouts.flutterRoot.path, repoName),
          ).countingFingerprint,
          report: LineAgeReport(
            repoName: repoName,
            months: const [],
            totalLinesByFile: const {},
            totalLines: totalLines,
            fileCount: 1,
          ),
        ),
      );
    }
    final uncommittedByFolder = <String, UncommittedEdit>{
      for (final SampleApp app in apps) app.folder: app.uncommitted,
      'monorepo': _monorepoUncommitted,
    };
    UncommittedChangesCache.instance.resetForTest(
      countChangesOverride: (gitRoot, {withinFolder}) async {
        final String repoFolder = path.relative(
          gitRoot,
          from: checkouts.flutterRoot.path,
        );
        final UncommittedEdit edit =
            uncommittedByFolder[withinFolder == null
                ? repoFolder
                : path.join(repoFolder, withinFolder)] ??
            const UncommittedEdit(added: 0, removed: 0);
        return UncommittedChangeCounts(
          added: edit.added,
          removed: edit.removed,
          isClean: !(edit.added > 0 || edit.removed > 0),
        );
      },
    );
    await UncommittedChangesCache.instance.refreshAll(
      checkouts.projects.map((project) => project.path),
    );
    await Future.wait(
      _iconPngBytesByFolder.values.map(ProjectAppIconTile.titleColor),
    );
    return checkouts;
  }

  List<WorkbenchProject> get projects {
    final DateTime now = clock.now();
    return apps.mapL(
      (app) => WorkbenchProject(
        projectId: app.folder,
        name: path.basename(app.folder),
        path: path.join(flutterRoot.path, app.folder),
        platforms: app.platforms,
        lastDeployedAt: {
          for (final MapEntry(key: platform, value: ago)
              in app.deployedAgo.entries)
            platform: now.subtract(ago),
        },
        sourceStatus: app.sourceStatus,
        iconPngBytes: _iconPngBytesByFolder[app.folder],
        syncDatabaseBackup: app.backupAgo == null
            ? null
            : SyncDatabaseBackup(
                databaseName: path.basename(app.folder),
                lastBackupAt: now.subtract(app.backupAgo!),
              ),
      ),
    );
  }

  void delete() => flutterRoot.parent.deleteSync(recursive: true);

  /// Decodes every app icon, and waits for the name tints sampled from them, so
  /// a golden shows both.
  Future<void> precacheIcons(WidgetTester tester) async {
    final icons = find.descendant(
      of: find.byType(ProjectAppIconTile),
      matching: find.byType(Image),
    );
    await tester.loadImages();
    final decoded = tester.widgetList<RawImage>(
      find.descendant(of: icons, matching: find.byType(RawImage)),
    );
    expect(decoded, isNotEmpty);
    expect(decoded.every((image) => image.image != null), isTrue);
    var isEveryNameTinted = false;
    Future.wait([
      for (final tile in tester.widgetList<ProjectAppIconTile>(
        find.byType(ProjectAppIconTile),
      ))
        if (tile.iconPngBytes case final bytes?)
          ProjectAppIconTile.titleColor(bytes),
    ]).then((_) => isEveryNameTinted = true);
    // Sampling hands over between the engine, which needs real time, and the
    // test's fake clock, which only a pump advances.
    while (!isEveryNameTinted) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
  }
}

/// A fleet mid-session: the finances iPhone deploy running a few minutes
/// before its typical finish, books queued behind it, books running on the
/// Simulator, weather starting on the Mac, stocks hitting an exception on
/// the Mac.
abstract final class SampleFleetActivity() {
  static DeployJob ongoingDeploy() => DeployJob(
    jobId: 'job-finances-ios',
    projectId: 'finances',
    projectName: 'finances',
    platform: DeployPlatform.ios,
    force: false,
    status: DeployJobStatus.running,
    log: 'building…',
    createdAt: clock.now().subtract(const Duration(minutes: 2, seconds: 30)),
  );

  static DeployQueue deployQueue() => DeployQueue(
    waiting: [
      DeployJob(
        jobId: 'job-books-ios',
        projectId: 'books',
        projectName: 'books',
        platform: DeployPlatform.ios,
        force: false,
        status: DeployJobStatus.waiting,
        log: '',
        createdAt: clock.now(),
      ),
    ],
  );

  /// Six-minute finances iPhone deploys, the baseline for time left.
  static List<DeployRunRecord> deployHistory() {
    final DateTime now = clock.now();
    return [
      for (var daysAgo = 1; daysAgo <= 3; daysAgo++)
        DeployRunRecord(
          runId: 'run-$daysAgo',
          projectId: 'finances',
          projectName: 'finances',
          platform: DeployPlatform.ios,
          force: false,
          status: DeployJobStatus.succeeded,
          startedAt: now.subtract(Duration(days: daysAgo)),
          finishedAt: now
              .subtract(Duration(days: daysAgo))
              .add(const Duration(minutes: 6)),
        ),
    ];
  }

  static StubLocalRunRegistry runRegistry() => StubLocalRunRegistry([
    runningControls(
      projectId: 'books',
      projectName: 'books',
      device: FlutterRunDevice.meSim,
    ),
    controlsWithStatus(
      LocalRunStatus.starting,
      projectId: 'weather',
      projectName: 'weather',
      device: FlutterRunDevice.macos,
    ),
    controlsWithStatus(
      LocalRunStatus.running,
      projectId: 'stocks',
      projectName: 'stocks',
      device: FlutterRunDevice.macos,
      flutterException: const FlutterRunException(
        library: 'widgets library',
        assertion: 'A RenderFlex overflowed by 12 pixels on the right.',
      ),
    ),
  ]);

  /// [onPhone] is the phone's trigger, which can sign out.
  static DeployTrigger trigger(
    List<WorkbenchProject> projects, {
    bool onPhone = false,
  }) => sampleDeployTrigger(
    projects,
    onPhone: onPhone,
    activeJob: ongoingDeploy(),
    deployQueue: deployQueue(),
    deployHistory: deployHistory(),
  );
}

/// Sessions as given, whatever is open on this Mac.
class SampleAgentsAtWork(final List<AgentWork> agents) extends AgentsAtWork {
  this
    : super(
        openSessions: OpenAgentSessions(claudeFolder: ''),
        changeLog: AgentChangeLog(folder: ''),
        changeHookCheck: ChangeHookCheck(claudeFolder: ''),
        deployRequests: DeployRequests(),
      );

  @override
  Future<OpenAgents> read(
    Iterable<String> gitRoots, {
    bool withDiffs = false,
  }) async => OpenAgents(agents: agents);
}

DeployTrigger sampleDeployTrigger(
  List<WorkbenchProject> projects, {
  bool onPhone = false,
  DeployJob? activeJob,
  List<DeployRunRecord> deployHistory = const [],

  /// Called with each page's start bound; throw to fail that page.
  void Function(DateTime? startedBefore)? onHistoryPageRequested,
  DeployQueue deployQueue = const DeployQueue(),
  BackupReport backupReport = const BackupReport(apps: []),
  FactoryReport? factoryReport,
  List<String?>? stoppedOwnerIds,
  FactoryTimelineRecord factoryTimeline = FactoryTimelineRecord.empty,

  /// Called as each read of the timeline is asked for, with how far back, which
  /// it then waits on.
  Future<void> Function(DateTime since)? onTimelineRead,
  Future<IdleCyclesStatus> Function()? fetchIdleCycles,
  Future<IdleCyclesStatus> Function(bool isOn)? switchIdleCycles,
  Future<DashboardReport> Function()? fetchDashboard,
  List<HeldCheckout> heldCheckouts = const [],
  Future<void> Function(HeldCheckout checkout)? handOverCheckout,
  bool isMacAsleep = false,
  SlowChecks? slowChecks,
  AgentsAtWork? agentsAtWork,
  OpenAgents openAgents = const OpenAgents(agents: []),
  Future<DeployJob> Function({
    required String projectId,
    required Deploy deploy,
  })?
  startDeploy,
}) {
  final FactoryReport report =
      factoryReport ??
      FactoryReport(
        memoryTotalGB: 16,
        swapTotalGB: 2,
        diskTotalGB: 460,
        vitalsHistory: [
          MachineReading(
            at: DateTime(2026),
            load: 1,
            memoryUsedGB: 8,
            swapUsedGB: 0,
            freeDiskGB: 100,
          ),
        ],
        isPaused: false,
        holdReason: null,
        warnings: [],
        load: 1,
        coreCount: 8,
        freeDiskGB: 100,
        gpuPercent: 0,
        gpuApps: [],
        owners: [],
        bootedSimulators: [],
      );
  return DeployTrigger(
    sourceRepos: CheckoutSourceRepos(
      flutterRoots: const [],
      agentsAtWork: agentsAtWork,
    ),
    showSignOut: onPhone,
    preferredPlatforms: onPhone
        ? const [DeployPlatform.ios, DeployPlatform.macos]
        : DeployPlatform.targetOrder,
    listProjects: () async =>
        isMacAsleep ? throw const SocketException('asleep') : projects,
    evaluateSourceChanges:
        ({void Function(SourceChangesProgress progress)? onProgress}) async {
          return projects;
        },
    startDeploy:
        startDeploy ??
        ({required String projectId, required Deploy deploy}) async =>
            throw UnimplementedError(),
    fetchJob: (jobId) async {
      if (activeJob?.jobId == jobId) return activeJob!;
      final run = deployHistory.firstWhere((run) => run.runId == jobId);
      return DeployJob(
        jobId: run.runId,
        projectId: run.projectId,
        projectName: run.projectName,
        platform: run.platform,
        force: run.force,
        status: run.status,
        log: '',
        createdAt: run.startedAt,
        startedAt: run.startedAt,
        finishedAt: run.finishedAt,
      );
    },
    fetchActiveJob: () async => activeJob,
    listDeployHistory: ({startedBefore}) async {
      onHistoryPageRequested?.call(startedBefore);
      return deployHistory
          .where(
            (run) =>
                startedBefore == null || run.startedAt.isBefore(startedBefore),
          )
          .take(DeployRunRecord.historyPageSize)
          .toList();
    },
    fetchBackupReport: () async => backupReport,
    fetchFactoryReport: () async => report,
    fetchReleaseTrain: () async => report.releaseTrain,
    fetchTestRuns: () async => report.testRuns,
    fetchFactoryTimeline: ({required since}) async {
      await onTimelineRead?.call(since);
      return factoryTimeline;
    },
    fetchDashboard: fetchDashboard,
    fetchIdleCycles: fetchIdleCycles,
    switchIdleCycles: switchIdleCycles,
    fetchHeldCheckouts: () async => heldCheckouts,
    handOverCheckout: handOverCheckout,
    pauseFactory: () async {},
    resumeFactory: () async {},
    stopFactory: ({ownerId}) async => stoppedOwnerIds?.add(ownerId),
    fetchOpenAgents: () async => openAgents,
    fetchSlowChecks: () async => slowChecks ?? (throw UnimplementedError()),
    fetchDeployQueue: () async => deployQueue,
    cancelQueuedDeploy: (jobId) async {},
    cancelOngoingDeploy: () async {},
    reorderQueuedDeploy: ({required jobId, required toIndex}) async {},
    startHeldDeploy: (_) async {},
  );
}

StubLocalRunControls runningControls({
  required String projectId,
  required String projectName,
  required FlutterRunDevice device,
}) => controlsWithStatus(
  LocalRunStatus.running,
  projectId: projectId,
  projectName: projectName,
  device: device,
);

StubLocalRunControls idleControls({
  required String projectId,
  required String projectName,
  required FlutterRunDevice device,
}) => controlsWithStatus(
  LocalRunStatus.idle,
  projectId: projectId,
  projectName: projectName,
  device: device,
);

StubLocalRunControls controlsWithStatus(
  LocalRunStatus status, {
  required String projectId,
  required String projectName,
  required FlutterRunDevice device,
  FlutterRunException? flutterException,
}) {
  return StubLocalRunControls(
    LocalRunState(
      status: status,
      log: status == LocalRunStatus.running
          ? 'A Dart VM Service on ${device.label} is available'
          : '',
      readyForKeyCommands: status == LocalRunStatus.running,
      projectId: projectId,
      projectName: projectName,
      projectPath: '/tmp/$projectId',
      deviceKey: device.key,
      deviceLabel: device.label,
      flutterDeviceId: device.flutterDeviceId,
      flutterException: flutterException,
    ),
  );
}

class StubLocalRunRegistry(List<StubLocalRunControls> slots)
    implements LocalRunRegistry {
  this {
    for (final slot in slots) {
      final runKey = slot.state.runKey;
      if (runKey == null) {
        throw StateError('stub run is missing projectId/deviceKey');
      }
      _slots[runKey] = slot;
    }
  }

  final Map<LocalRunKey, StubLocalRunControls> _slots = {};
  final _changes = StreamController<void>.broadcast();
  final _stateUpdates = StreamController<LocalRunState>.broadcast();

  void dispose() {
    unawaited(_changes.close());
    unawaited(_stateUpdates.close());
    for (final slot in _slots.values) {
      slot.dispose();
    }
  }

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Stream<LocalRunState> get stateUpdates => _stateUpdates.stream;

  @override
  List<LocalRunState> get knownStates =>
      _slots.values.mapL((slot) => slot.state);

  @override
  int get activeCount => _slots.values.where((slot) => slot.isActive).length;

  @override
  LocalRunState stateFor(LocalRunKey runKey) =>
      _slots[runKey]?.state ?? LocalRunState.idle;

  @override
  LocalRunControls controlsFor(LocalRunKey runKey) {
    return _slots.putIfAbsent(
      runKey,
      () => StubLocalRunControls(LocalRunState.idle),
    );
  }
}

class StubLocalRunControls(final LocalRunState _state)
    implements LocalRunControls {
  final _updates = StreamController<LocalRunState>.broadcast();

  void dispose() {
    unawaited(_updates.close());
  }

  @override
  LocalRunState get state => _state;

  @override
  Stream<LocalRunState> get updates => _updates.stream;

  @override
  bool get isActive => _state.status.isActive;

  @override
  Future<void> start(
    WorkbenchProject project, {
    required FlutterRunDevice device,
    String requestedBy = BuildRequester.workbenchApp,
  }) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> reload() async {}

  @override
  Future<void> restart() async {}

  @override
  Future<void> rebuild({
    String requestedBy = BuildRequester.workbenchApp,
  }) async {}

  @override
  Future<void> setInfoLogs(bool enabled) async {}

  @override
  Future<String> evaluateInApp(
    String expression, {
    String? librarySuffix,
  }) async => '';
}
