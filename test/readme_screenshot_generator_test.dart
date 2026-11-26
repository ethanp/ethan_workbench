import 'dart:async';
import 'dart:io';

import 'package:ethan_utils/ethan_utils.dart';

import 'package:ethan_ui/ethan_ui.dart';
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
import 'package:ethan_workbench/projects/projects_screen.dart';
import 'package:ethan_workbench/projects/source_changes_progress.dart';
import 'package:ethan_workbench/projects/workbench_project.dart';
import 'package:ethan_workbench/run/flutter_run_device.dart';
import 'package:ethan_workbench/run/local_run_controls.dart';
import 'package:ethan_workbench/run/local_run_key.dart';
import 'package:ethan_workbench/run/local_run_registry.dart';
import 'package:ethan_workbench/run/local_run_state.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

const _desktopSize = Size(1600, 900);

void main() {
  setUpAll(ETheme.loadFontsForWidgetTests);

  testWidgets('writes projects homescreen for README', (tester) async {
    await tester.binding.setSurfaceSize(_desktopSize);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final _SampleCheckouts checkouts = (await tester.runAsync(
      _SampleCheckouts.create,
    ))!;
    addTearDown(checkouts.delete);

    final bookTrack = _runningControls(
      projectId: 'book_track',
      projectName: 'book_track',
      device: FlutterRunDevice.macos,
    );
    final registry = _StubLocalRunRegistry([
      bookTrack,
      _idleControls(
        projectId: 'workouts',
        projectName: 'workouts',
        device: FlutterRunDevice.macos,
      ),
      _idleControls(
        projectId: 'spend_trends',
        projectName: 'spend_trends',
        device: FlutterRunDevice.macos,
      ),
      _idleControls(
        projectId: 'health_notes',
        projectName: 'health_notes',
        device: FlutterRunDevice.macos,
      ),
    ]);
    addTearDown(registry.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: ETheme.material3Dark,
        debugShowCheckedModeBanner: false,
        home: ProjectsScreen(
          trigger: _trigger(
            checkouts.projects,
            activeJob: DeployJob(
              jobId: 'job-workouts',
              projectId: 'workouts',
              projectName: 'workouts',
              platform: DeployPlatform.ios,
              force: false,
              status: DeployJobStatus.running,
              log: 'building…',
              createdAt: DateTime(2026, 9, 12),
            ),
          ),
          localRunRegistry: registry,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await _letGitRecountsFinish(tester);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../screenshots/projects.png'),
    );
    // The golden comparison runs in real time, so recounts move on during it.
    await _letGitRecountsFinish(tester);
  });
}

/// The screen recounts uncommitted changes with real git processes. Each git
/// step waits on a fake-clock timer, then on the real process: alternate the
/// two until no step is left behind the fake clock.
Future<void> _letGitRecountsFinish(WidgetTester tester) async {
  for (var settleRound = 0; settleRound < 20; settleRound++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    // A bare pump() never moves the fake clock, so the zero-length timer
    // that starts each git process would stay queued.
    await tester.pump(Duration.zero);
  }
}

/// Lines an app's working tree adds and removes versus HEAD.
class const _UncommittedEdit({
  required final int added,
  required final int removed,
});

/// Real git checkouts on disk, since repo groups and SOURCE read them:
/// four apps with a repo each, plus two apps sharing one monorepo.
/// Uncommitted edits and Line age totals are seeded so SOURCE shows numbers.
class _SampleCheckouts(final Directory flutterRoot) {
  static const _singleRepoApps = [
    'book_track',
    'workouts',
    'spend_trends',
    'health_notes',
  ];
  static const _monorepoApps = ['ios_app', 'macos_app'];

  static const _uncommittedEdits = {
    'book_track': _UncommittedEdit(added: 12, removed: 3),
    'spend_trends': _UncommittedEdit(added: 48, removed: 20),
    'ios_app': _UncommittedEdit(added: 31, removed: 7),
    'macos_app': _UncommittedEdit(added: 6, removed: 2),
  };
  static const _lineAgeTotalByRepo = {
    'book_track': 10800,
    'workouts': 24600,
    'spend_trends': 31200,
    'health_notes': 18900,
    'monorepo': 52400,
  };

  static Future<_SampleCheckouts> create() async {
    final checkouts = _SampleCheckouts(
      Directory(
        path.join(
          Directory.systemTemp.createTempSync('readme_checkouts_').path,
          'Flutter',
        ),
      )..createSync(),
    );
    for (final appName in _singleRepoApps) {
      await checkouts._initRepo(appName, appFolders: ['.']);
      await checkouts._editUncommitted(appName, appFolder: appName);
    }
    await checkouts._initRepo(
      'monorepo',
      appFolders: _monorepoApps.mapL((appName) => 'apps/$appName'),
    );
    for (final appName in _monorepoApps) {
      await checkouts._editUncommitted(
        appName,
        appFolder: path.join('monorepo', 'apps', appName),
      );
    }
    LineAgeCache.instance.resetForTest();
    for (final MapEntry(key: repoName, value: totalLines)
        in _lineAgeTotalByRepo.entries) {
      LineAgeCache.instance.put(
        gitRoot: path.join(checkouts.flutterRoot.path, repoName),
        measured: MeasuredLineAge(
          gitState: const ProjectSourceGitState(
            headCommit: null,
            headCommittedAt: null,
            uncommittedFileStamps: {},
          ),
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
    UncommittedChangesCache.instance.resetForTest();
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

  /// Each app folder starts with 40 committed lines in `lib/main.dart`.
  Future<void> _initRepo(
    String repoName, {
    required List<String> appFolders,
  }) async {
    final repo = Directory(path.join(flutterRoot.path, repoName))..createSync();
    await _git(repo, ['init', '-b', 'main']);
    await _git(repo, ['config', 'user.email', 'readme@example.com']);
    await _git(repo, ['config', 'user.name', 'README']);
    for (final appFolder in appFolders) {
      File(path.join(repo.path, appFolder, 'lib', 'main.dart'))
        ..createSync(recursive: true)
        ..writeAsStringSync(_numberedLines('committed', 40));
    }
    await _git(repo, ['add', '.']);
    await _git(repo, ['commit', '-m', 'init']);
  }

  /// Replaces the first removed lines of `lib/main.dart` and adds the rest.
  Future<void> _editUncommitted(
    String appName, {
    required String appFolder,
  }) async {
    final _UncommittedEdit? edit = _uncommittedEdits[appName];
    if (edit == null) return;
    File(path.join(flutterRoot.path, appFolder, 'lib', 'main.dart'))
        .writeAsStringSync(
          _numberedLines('edited', edit.added) +
              _numberedLines(
                'committed',
                40,
              ).split('\n').skip(edit.removed).join('\n'),
        );
  }

  String _numberedLines(String label, int count) => [
    for (var lineNumber = 0; lineNumber < count; lineNumber++)
      '// $label $lineNumber\n',
  ].join();

  Future<void> _git(Directory repo, List<String> args) async {
    final ProcessResult process = await Process.run(
      'git',
      args,
      workingDirectory: repo.path,
    );
    if (process.exitCode != 0) {
      throw StateError('git ${args.join(' ')}: ${process.stderr}');
    }
  }
}

DeployTrigger _trigger(
  List<WorkbenchProject> projects, {
  DeployJob? activeJob,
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
    listDeployHistory: () async => const <DeployRunRecord>[],
    fetchDeployQueue: () async => const DeployQueue(),
    cancelQueuedDeploy: (jobId) async {},
    cancelOngoingDeploy: () async {},
    reorderQueuedDeploy: ({required jobId, required toIndex}) async {},
  );
}

_StubLocalRunControls _runningControls({
  required String projectId,
  required String projectName,
  required FlutterRunDevice device,
}) {
  return _StubLocalRunControls(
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

_StubLocalRunControls _idleControls({
  required String projectId,
  required String projectName,
  required FlutterRunDevice device,
}) {
  return _StubLocalRunControls(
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

class _StubLocalRunRegistry(List<_StubLocalRunControls> slots)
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

  final Map<LocalRunKey, _StubLocalRunControls> _slots = {};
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
      () => _StubLocalRunControls(LocalRunState.idle),
    );
  }
}

class _StubLocalRunControls(final LocalRunState _state)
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
  Future<void> hotReload() async {}

  @override
  Future<void> hotRestart() async {}

  @override
  Future<void> fullRestart() async {}

  @override
  Future<void> setInfoLogs(bool enabled) async {}

  @override
  Future<String> evaluateInApp(
    String expression, {
    String? librarySuffix,
  }) async => '';
}
