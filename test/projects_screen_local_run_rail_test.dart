import 'dart:async';

import 'package:ethan_utils/ethan_utils.dart';

import 'package:ethan_workbench/deploy/deploy_job.dart';
import 'package:ethan_workbench/deploy/deploy.dart';
import 'package:ethan_workbench/deploy/deploy_platform.dart';
import 'package:ethan_workbench/deploy/deploy_queue.dart';
import 'package:ethan_workbench/deploy/deploy_queue_panel.dart';
import 'package:ethan_workbench/deploy/deploy_run_record.dart';
import 'package:ethan_workbench/deploy/deploy_trigger.dart';
import 'package:ethan_workbench/deploy/job_screen.dart';
import 'package:ethan_workbench/projects/projects_screen.dart';
import 'package:ethan_workbench/projects/source_changes_progress.dart';
import 'package:ethan_workbench/projects/workbench_project.dart';
import 'package:ethan_workbench/run/flutter_run_device.dart';
import 'package:ethan_workbench/run/local_run_controls.dart';
import 'package:ethan_workbench/run/local_run_key.dart';
import 'package:ethan_workbench/run/local_run_registry.dart';
import 'package:ethan_workbench/run/local_run_screen.dart';
import 'package:ethan_workbench/run/local_run_state.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ethan_workbench/run/local_run_switcher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('wide homescreen shows a restored run in the right pane', (
    tester,
  ) async {
    final registry = _StubLocalRunRegistry([
      _runningControls(
        projectId: 'book_track',
        projectName: 'book_track',
        device: FlutterRunDevice.macos,
      ),
    ]);
    addTearDown(registry.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: ProjectsScreen(
          trigger: _trigger([_macosProject('book_track')]),
          localRunRegistry: registry,
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(LocalRunDetail), findsOneWidget);
    expect(find.byType(LocalRunScreen), findsNothing);
    expect(_runTile('book_track'), findsOneWidget);
  });

  testWidgets('tapping Run on a wide homescreen opens that run in the pane', (
    tester,
  ) async {
    final bookTrack = _runningControls(
      projectId: 'book_track',
      projectName: 'book_track',
      device: FlutterRunDevice.macos,
    );
    final spendTrends = _idleControls(
      projectId: 'spend_trends',
      projectName: 'spend_trends',
      device: FlutterRunDevice.macos,
    );
    final registry = _StubLocalRunRegistry([bookTrack, spendTrends]);
    addTearDown(registry.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: ProjectsScreen(
          trigger: _trigger([
            _macosProject('book_track'),
            _macosProject('spend_trends'),
          ]),
          localRunRegistry: registry,
        ),
      ),
    );
    await tester.pump();
    expect(_runTile('book_track'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('spend_trends')), findsOneWidget);

    await tester.tap(_runCellForProject('spend_trends', running: false));
    await tester.pump();

    expect(spendTrends.startCount, 1);
    expect(_runTile('spend_trends'), findsOneWidget);
    expect(find.byType(LocalRunScreen), findsNothing);
  });

  testWidgets('compact homescreen still pushes the run screen', (tester) async {
    final registry = _StubLocalRunRegistry([
      _runningControls(
        projectId: 'book_track',
        projectName: 'book_track',
        device: FlutterRunDevice.macos,
      ),
    ]);
    addTearDown(registry.dispose);

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) {
          return MediaQuery(
            data: MediaQuery.of(context).copyWith(size: const Size(390, 844)),
            child: child!,
          );
        },
        home: ProjectsScreen(
          trigger: _trigger([_macosProject('book_track')]),
          localRunRegistry: registry,
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(LocalRunDetail), findsNothing);
    expect(find.byKey(const ValueKey<String>('book_track')), findsOneWidget);

    await tester.tap(_runCellForProject('book_track', running: true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(LocalRunScreen), findsOneWidget);
  });

  testWidgets('run and deploy stay visible as separate panes', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final registry = _StubLocalRunRegistry([
      _runningControls(
        projectId: 'book_track',
        projectName: 'book_track',
        device: FlutterRunDevice.macos,
      ),
    ]);
    addTearDown(registry.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: ProjectsScreen(
          trigger: _trigger([
            _macosProject('book_track'),
          ], activeJob: _runningIosJob('workouts')),
          localRunRegistry: registry,
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(LocalRunDetail), findsOneWidget);
    expect(_runTile('book_track'), findsOneWidget);
    expect(find.byType(DeployQueuePanel), findsOneWidget);
    expect(find.text('workouts'), findsOneWidget);
  });

  testWidgets('run pane lists every live app and switches on tap', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final registry = _StubLocalRunRegistry([
      _runningControls(
        projectId: 'book_track',
        projectName: 'book_track',
        device: FlutterRunDevice.macos,
        log: 'book_track vm is up',
      ),
      _runningControls(
        projectId: 'spend_trends',
        projectName: 'spend_trends',
        device: FlutterRunDevice.macos,
        log: 'spend_trends vm is up',
      ),
    ]);
    addTearDown(registry.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: ProjectsScreen(
          trigger: _trigger([
            _macosProject('book_track'),
            _macosProject('spend_trends'),
          ]),
          localRunRegistry: registry,
        ),
      ),
    );
    await tester.pump();

    expect(_runTile('book_track'), findsOneWidget);
    expect(_runTile('spend_trends'), findsOneWidget);
    expect(find.text('book_track vm is up'), findsOneWidget);
    expect(find.text('spend_trends vm is up'), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('spend_trends__macos')));
    await tester.pump();

    expect(find.text('spend_trends vm is up'), findsOneWidget);
    expect(find.text('book_track vm is up'), findsNothing);
    expect(find.byType(LocalRunScreen), findsNothing);
  });

  testWidgets('starting the simulator closes a finished deploy pane', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final liveDeploy = _LiveDeploy(_runningIosJob('book_track'));
    addTearDown(liveDeploy.dispose);
    final registry = _StubLocalRunRegistry([
      _idleControls(
        projectId: 'book_track',
        projectName: 'book_track',
        device: FlutterRunDevice.meSim,
      ),
    ]);
    addTearDown(registry.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: ProjectsScreen(
          trigger: _trigger([
            _iosProject('book_track'),
          ], liveDeploy: liveDeploy),
          localRunRegistry: registry,
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byTooltip('Deploy to iPhone · Running'));
    await tester.pump();
    expect(find.byType(DeployJobDetail), findsOneWidget);

    liveDeploy.succeed();
    await tester.pump();
    expect(find.byType(DeployJobDetail), findsOneWidget);

    await tester.tap(find.byTooltip('Run on Simulator'));
    await tester.pump();

    expect(find.byType(DeployJobDetail), findsNothing);
    expect(find.byType(DeployQueuePanel), findsNothing);
    expect(find.byType(LocalRunDetail), findsOneWidget);
    expect(find.byType(LocalRunScreen), findsNothing);
  });

  testWidgets('starting the simulator keeps an in-progress deploy pane', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final liveDeploy = _LiveDeploy(_runningIosJob('book_track'));
    addTearDown(liveDeploy.dispose);
    final registry = _StubLocalRunRegistry([
      _idleControls(
        projectId: 'book_track',
        projectName: 'book_track',
        device: FlutterRunDevice.meSim,
      ),
    ]);
    addTearDown(registry.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: ProjectsScreen(
          trigger: _trigger([
            _iosProject('book_track'),
          ], liveDeploy: liveDeploy),
          localRunRegistry: registry,
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byTooltip('Deploy to iPhone · Running'));
    await tester.pump();

    await tester.tap(find.byTooltip('Run on Simulator'));
    await tester.pump();

    expect(find.byType(DeployJobDetail), findsOneWidget);
    expect(find.byType(LocalRunDetail), findsOneWidget);
  });
}

Finder _runCellForProject(String projectId, {required bool running}) {
  return find.descendant(
    of: find.byKey(ValueKey<String>(projectId)),
    matching: find.byTooltip(running ? 'Run on Mac · Running' : 'Run on Mac'),
  );
}

WorkbenchProject _macosProject(String name) => WorkbenchProject(
  projectId: name,
  name: name,
  path: '/tmp/$name',
  platforms: {DeployPlatform.macos},
);

WorkbenchProject _iosProject(String name) => WorkbenchProject(
  projectId: name,
  name: name,
  path: '/tmp/$name',
  platforms: {DeployPlatform.ios},
);

class _LiveDeploy(DeployJob initial) {
  DeployJob job = initial;
  DeployJob? activeJob = initial;
  final updates = StreamController<DeployJob>.broadcast();

  void succeed() {
    job = job.copyWith(
      status: DeployJobStatus.succeeded,
      log: 'deployed',
      finishedAt: DateTime(2026, 1, 1, 0, 5),
      exitCode: 0,
    );
    activeJob = null;
    updates.add(job);
  }

  void dispose() {
    unawaited(updates.close());
  }
}

DeployJob _runningIosJob(String projectName) {
  return DeployJob(
    jobId: 'job-$projectName',
    projectId: projectName,
    projectName: projectName,
    platform: DeployPlatform.ios,
    force: false,
    status: DeployJobStatus.running,
    log: 'building…',
    createdAt: DateTime(2026, 1, 1),
  );
}

DeployTrigger _trigger(
  List<WorkbenchProject> projects, {
  DeployJob? activeJob,
  _LiveDeploy? liveDeploy,
}) {
  return DeployTrigger(
    listProjects: () async => projects,
    evaluateSourceChanges:
        ({void Function(SourceChangesProgress progress)? onProgress}) async {
          return projects;
        },
    startDeploy: ({required String projectId, required Deploy deploy}) async =>
        throw UnimplementedError(),
    fetchJob: (jobId) async {
      final liveJob = liveDeploy?.job;
      if (liveJob != null && liveJob.jobId == jobId) return liveJob;
      if (activeJob?.jobId == jobId) return activeJob!;
      throw UnimplementedError();
    },
    fetchActiveJob: () async => liveDeploy?.activeJob ?? activeJob,
    jobUpdates: liveDeploy?.updates.stream,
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
  String? log,
}) {
  return _StubLocalRunControls(
    LocalRunState(
      status: LocalRunStatus.running,
      log: log ?? 'A Dart VM Service on ${device.label} is available',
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
      _listenTo(slot);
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
    return _slots.putIfAbsent(runKey, () {
      final slot = _StubLocalRunControls(LocalRunState.idle);
      _listenTo(slot);
      return slot;
    });
  }

  void _listenTo(_StubLocalRunControls slot) {
    slot.updates.listen((state) {
      if (!_stateUpdates.isClosed) {
        _stateUpdates.add(state);
      }
    });
  }
}

class _StubLocalRunControls(var LocalRunState _state)
    implements LocalRunControls {
  var startCount = 0;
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
  }) async {
    startCount += 1;
    _state = LocalRunState(
      status: LocalRunStatus.running,
      log: 'started',
      readyForKeyCommands: true,
      projectId: project.projectId,
      projectName: project.name,
      projectPath: project.path,
      deviceKey: device.key,
      deviceLabel: device.label,
      flutterDeviceId: device.flutterDeviceId,
    );
    _updates.add(_state);
  }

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

/// A run's tile in the Run pane, found by its project name.
Finder _runTile(String projectName) => find.descendant(
  of: find.byType(LocalRunSwitcher),
  matching: find.text(projectName),
);
