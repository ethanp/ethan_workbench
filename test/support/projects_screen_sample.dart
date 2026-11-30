import 'dart:async';
import 'dart:io';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:ethan_workbench/commit/uncommitted_change_counts.dart';
import 'package:ethan_workbench/commit/uncommitted_changes_cache.dart';
import 'package:ethan_workbench/deploy/deploy_job.dart';
import 'package:ethan_workbench/deploy/deploy.dart';
import 'package:ethan_workbench/deploy/deploy_platform.dart';
import 'package:ethan_workbench/deploy/deploy_queue.dart';
import 'package:ethan_workbench/deploy/deploy_run_record.dart';
import 'package:ethan_workbench/deploy/deploy_trigger.dart';
import 'package:ethan_workbench/line_age/line_age_analyzer.dart';
import 'package:ethan_workbench/line_age/line_age_cache.dart';
import 'package:ethan_workbench/line_age/line_age_report.dart';
import 'package:ethan_workbench/line_age/project_source_git_state.dart';
import 'package:ethan_workbench/projects/source_changes_progress.dart';
import 'package:ethan_workbench/projects/workbench_project.dart';
import 'package:ethan_workbench/run/flutter_run_device.dart';
import 'package:ethan_workbench/run/local_run_controls.dart';
import 'package:ethan_workbench/run/local_run_key.dart';
import 'package:ethan_workbench/run/local_run_registry.dart';
import 'package:ethan_workbench/run/local_run_state.dart';
import 'package:path/path.dart' as path;

/// Lines an app's working tree adds and removes versus HEAD.
class const UncommittedEdit({
  required final int added,
  required final int removed,
});

/// Fixture checkouts: a `.git` folder marks each repo root, since repo groups
/// and SOURCE find roots on disk. Four apps with a repo each, plus two apps
/// sharing one monorepo. No git process runs: uncommitted +/- counts and Line
/// age totals are stubbed fixed values, so SOURCE shows numbers.
class SampleCheckouts(final Directory flutterRoot) {
  static const _singleRepoApps = [
    'book_track',
    'workouts',
    'spend_trends',
    'health_notes',
  ];
  static const _monorepoApps = ['ios_app', 'macos_app'];

  static const _uncommittedEditsByFolder = {
    'book_track': UncommittedEdit(added: 12, removed: 3),
    'spend_trends': UncommittedEdit(added: 48, removed: 20),
    'monorepo/apps/ios_app': UncommittedEdit(added: 31, removed: 7),
    'monorepo/apps/macos_app': UncommittedEdit(added: 6, removed: 2),
    'monorepo': UncommittedEdit(added: 37, removed: 9),
  };
  static const _lineAgeTotalByRepo = {
    'book_track': 10800,
    'workouts': 24600,
    'spend_trends': 31200,
    'health_notes': 18900,
    'monorepo': 52400,
  };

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
      Directory(
        path.join(checkouts.flutterRoot.path, repoName, '.git'),
      ).createSync(recursive: true);
    }
    for (final appName in _monorepoApps) {
      Directory(
        path.join(checkouts.flutterRoot.path, 'monorepo', 'apps', appName),
      ).createSync(recursive: true);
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
    UncommittedChangesCache.instance.resetForTest(
      countChangesOverride: (gitRoot, {withinFolder}) async {
        final UncommittedEdit edit =
            _uncommittedEditsByFolder[withinFolder == null
                ? path.relative(gitRoot, from: checkouts.flutterRoot.path)
                : path.join(
                    path.relative(gitRoot, from: checkouts.flutterRoot.path),
                    withinFolder,
                  )] ??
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
    return checkouts;
  }

  List<WorkbenchProject> get projects => [
    for (final appName in _singleRepoApps)
      _macosProject(
        projectId: appName,
        appPath: path.join(flutterRoot.path, appName),
      ),
    for (final appName in _monorepoApps)
      _macosProject(
        projectId: 'monorepo/apps/$appName',
        appPath: path.join(flutterRoot.path, 'monorepo', 'apps', appName),
      ),
  ];

  void delete() => flutterRoot.parent.deleteSync(recursive: true);

  WorkbenchProject _macosProject({
    required String projectId,
    required String appPath,
  }) => WorkbenchProject(
    projectId: projectId,
    name: path.basename(appPath),
    path: appPath,
    platforms: {DeployPlatform.macos, DeployPlatform.ios},
  );
}

DeployTrigger sampleDeployTrigger(
  List<WorkbenchProject> projects, {
  DeployJob? activeJob,
  List<DeployRunRecord> deployHistory = const [],
  DeployQueue deployQueue = const DeployQueue(),
}) {
  return DeployTrigger(
    showLineAgeAnalysis: true,
    listProjects: () async => projects,
    evaluateSourceChanges:
        ({void Function(SourceChangesProgress progress)? onProgress}) async {
          return projects;
        },
    startDeploy: ({required String projectId, required Deploy deploy}) async =>
        throw UnimplementedError(),
    fetchJob: (jobId) async {
      if (activeJob?.jobId == jobId) return activeJob!;
      throw UnimplementedError();
    },
    fetchActiveJob: () async => activeJob,
    listDeployHistory: () async => deployHistory,
    fetchDeployQueue: () async => deployQueue,
    cancelQueuedDeploy: (jobId) async {},
    cancelOngoingDeploy: () async {},
    reorderQueuedDeploy: ({required jobId, required toIndex}) async {},
  );
}

StubLocalRunControls runningControls({
  required String projectId,
  required String projectName,
  required FlutterRunDevice device,
}) {
  return StubLocalRunControls(
    LocalRunState(
      status: LocalRunStatus.running,
      log: 'A Dart VM Service on ${device.label} is available',
      readyForKeyCommands: true,
      projectId: projectId,
      projectName: projectName,
      projectPath: '/tmp/$projectId',
      deviceKey: device.key,
      deviceLabel: device.label,
      flutterDeviceId: device.flutterDeviceId,
    ),
  );
}

StubLocalRunControls idleControls({
  required String projectId,
  required String projectName,
  required FlutterRunDevice device,
}) {
  return StubLocalRunControls(
    LocalRunState(
      status: LocalRunStatus.idle,
      log: '',
      readyForKeyCommands: false,
      projectId: projectId,
      projectName: projectName,
      projectPath: '/tmp/$projectId',
      deviceKey: device.key,
      deviceLabel: device.label,
      flutterDeviceId: device.flutterDeviceId,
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
  }) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> reload() async {}

  @override
  Future<void> restart() async {}

  @override
  Future<void> rebuild() async {}

  @override
  Future<void> setInfoLogs(bool enabled) async {}

  @override
  Future<String> evaluateInApp(
    String expression, {
    String? librarySuffix,
  }) async => '';
}
