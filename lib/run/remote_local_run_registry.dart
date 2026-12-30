import 'dart:async';

import 'package:ethan_utils/ethan_utils.dart';

import '../build/build_requester.dart';
import '../phone/deploy_http_client.dart';
import '../projects/workbench_project.dart';
import 'flutter_run_device.dart';
import 'local_run_controls.dart';
import 'local_run_key.dart';
import 'local_run_registry.dart';
import 'local_run_state.dart';

const _log = ELogger('RemoteLocalRun');

/// Phone-side proxy: drives Mac [MacLocalRunRegistry] over the LAN server.
class RemoteLocalRunRegistry({
  required final DeployServerClient server,
  var Future<void> Function()? onUnauthorized,
}) implements LocalRunRegistry {
  final Map<LocalRunKey, LocalRunState> _states = {};
  final Map<LocalRunKey, RemoteLocalRunSlot> _slots = {};
  final _changes = StreamController<void>.broadcast();
  final _stateUpdates = StreamController<LocalRunState>.broadcast();
  bool _listening = false;
  bool _closed = false;
  bool _wantListening = false;
  Timer? _pollTimer;

  /// The failure last warned of, until that request works again. Polls and
  /// reconnects repeat every second or two while the Mac is away.
  String? _snapshotFailure;
  String? _eventsFailure;

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Stream<LocalRunState> get stateUpdates => _stateUpdates.stream;

  @override
  List<LocalRunState> get knownStates => _states.values.toList();

  @override
  int get activeCount =>
      _states.values.where((runState) => runState.status.isActive).length;

  @override
  LocalRunState stateFor(LocalRunKey runKey) =>
      _states[runKey] ?? LocalRunState.idle;

  @override
  LocalRunControls controlsFor(LocalRunKey runKey) {
    return _slots.putIfAbsent(
      runKey,
      () => RemoteLocalRunSlot(remoteRunRegistry: this, runKey: runKey),
    );
  }

  void setOnUnauthorized(Future<void> Function()? callback) {
    onUnauthorized = callback;
  }

  void startListening() {
    if (_closed) return;
    _wantListening = true;
    _ensureListening();
    _pollTimer ??= Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(_pullSnapshot()),
    );
    unawaited(_pullSnapshot());
  }

  void stopListening() {
    _wantListening = false;
    _pollTimer?.cancel();
    _pollTimer = null;
    server.cancelRunEvents();
  }

  void _ensureListening() {
    if (_listening || !_wantListening || _closed) return;
    _listening = true;
    unawaited(_runEventsLoop());
  }

  Future<void> _runEventsLoop() async {
    try {
      while (_wantListening && !_closed) {
        var eventCount = 0;
        String? lastSignature;
        try {
          await for (final runState in server.watchLocalRunEvents()) {
            if (!_wantListening || _closed) break;
            eventCount += 1;
            _eventsFailure = null;
            final signature =
                '${runState.projectId}/${runState.deviceKey}:${runState.status.name}';
            if (signature != lastSignature || eventCount == 1) {
              _log.log(
                'SSE event #$eventCount ${runState.status.name} '
                'project=${runState.projectId} device=${runState.deviceKey} '
                'hasListeners=${_changes.hasListener}',
              );
              lastSignature = signature;
            }
            adopt(runState);
          }
          _warnOfEvents('SSE stream ended');
        } on ServerRequestException catch (error) {
          _warnOfEvents('SSE refused ${error.statusCode} ${error.message}');
          if (error.isUnauthorized) {
            final callback = onUnauthorized;
            if (callback != null) await callback();
            break;
          }
        } catch (error, stackTrace) {
          _warnOfEvents('SSE error, reconnecting: $error', stackTrace);
        }
        if (!_wantListening || _closed) break;
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    } finally {
      _listening = false;
      _log.log('SSE loop stopped want=$_wantListening');
      if (_wantListening && !_closed) {
        _ensureListening();
      }
    }
  }

  void _warnOfEvents(String failure, [StackTrace? stackTrace]) {
    if (failure == _eventsFailure) return;
    _eventsFailure = failure;
    _log.warn(failure, null, stackTrace);
  }

  void _warnOfSnapshot(String failure, [StackTrace? stackTrace]) {
    if (failure == _snapshotFailure) return;
    _snapshotFailure = failure;
    _log.warn(failure, null, stackTrace);
  }

  Future<void> _pullSnapshot() async {
    if (_closed || !_wantListening) return;
    try {
      final runStates = await server.fetchLocalRuns();
      _snapshotFailure = null;
      for (final runState in runStates) {
        adopt(runState);
      }
      _idleRunsTheDaemonDropped(runStates);
    } on ServerRequestException catch (error) {
      if (error.isUnauthorized) {
        _warnOfSnapshot('snapshot unauthorized');
        final callback = onUnauthorized;
        if (callback != null) await callback();
        return;
      }
      _warnOfSnapshot('snapshot failed: ${error.message}');
    } catch (error, stackTrace) {
      _warnOfSnapshot('snapshot failed: $error', stackTrace);
    }
  }

  /// The daemon lists every run it owns, so one missing from its snapshot
  /// ended without an event reaching us (e.g. the daemon restarted).
  void _idleRunsTheDaemonDropped(List<LocalRunState> snapshotStates) {
    final Set<LocalRunKey?> listedKeys = snapshotStates
        .map((runState) => runState.runKey)
        .toSet();
    final droppedActiveStates = _states.entries
        .where(
          (entry) =>
              !listedKeys.contains(entry.key) && entry.value.status.isActive,
        )
        .mapL((entry) => entry.value);
    for (final droppedState in droppedActiveStates) {
      adopt(
        droppedState.copyWith(
          status: LocalRunStatus.idle,
          readyForKeyCommands: false,
          reattached: false,
        ),
      );
    }
  }

  void adopt(LocalRunState runState) {
    final runKey = runState.runKey;
    if (runKey == null) return;
    final previous = _states[runKey];
    _states[runKey] = runState;
    if (previous == null || !previous.sameRowChromeAs(runState)) {
      if (!_changes.isClosed) {
        _changes.add(null);
      }
    }
    if (!_stateUpdates.isClosed) {
      _stateUpdates.add(runState);
    }
  }

  Future<void> close() async {
    _closed = true;
    _wantListening = false;
    _pollTimer?.cancel();
    _pollTimer = null;
    server.cancelRunEvents();
    await _changes.close();
    await _stateUpdates.close();
  }
}

class RemoteLocalRunSlot({
  required final RemoteLocalRunRegistry remoteRunRegistry,
  required final LocalRunKey runKey,
}) implements LocalRunControls {
  @override
  LocalRunState get state => remoteRunRegistry.stateFor(runKey);

  @override
  Stream<LocalRunState> get updates => remoteRunRegistry.stateUpdates.where(
    (runState) =>
        runState.projectId == runKey.projectId &&
        runState.deviceKey == runKey.deviceKey,
  );

  @override
  bool get isActive => state.status.isActive;

  @override
  Future<void> start(
    WorkbenchProject project, {
    required FlutterRunDevice device,
    String requestedBy = BuildRequester.workbenchApp,
  }) async {
    final runState = await remoteRunRegistry.server.startLocalRun(
      projectId: project.projectId,
      deviceKey: device.key,
    );
    remoteRunRegistry.adopt(runState);
  }

  @override
  Future<void> stop() async {
    final runState = await remoteRunRegistry.server.stopLocalRun(
      projectId: runKey.projectId,
      deviceKey: runKey.deviceKey,
    );
    remoteRunRegistry.adopt(runState);
  }

  @override
  Future<void> reload() async {
    final runState = await remoteRunRegistry.server.reloadLocalRun(
      projectId: runKey.projectId,
      deviceKey: runKey.deviceKey,
    );
    remoteRunRegistry.adopt(runState);
  }

  @override
  Future<void> restart() async {
    final runState = await remoteRunRegistry.server.restartLocalRun(
      projectId: runKey.projectId,
      deviceKey: runKey.deviceKey,
    );
    remoteRunRegistry.adopt(runState);
  }

  @override
  Future<void> rebuild({
    String requestedBy = BuildRequester.workbenchApp,
  }) async {
    final runState = await remoteRunRegistry.server.rebuildLocalRun(
      projectId: runKey.projectId,
      deviceKey: runKey.deviceKey,
    );
    remoteRunRegistry.adopt(runState);
  }

  @override
  Future<void> setInfoLogs(bool enabled) async {
    final runState = await remoteRunRegistry.server.setLocalRunInfoLogs(
      projectId: runKey.projectId,
      deviceKey: runKey.deviceKey,
      enabled: enabled,
    );
    remoteRunRegistry.adopt(runState);
  }

  @override
  Future<String> evaluateInApp(String expression, {String? librarySuffix}) =>
      remoteRunRegistry.server.evaluateInLocalRun(
        projectId: runKey.projectId,
        deviceKey: runKey.deviceKey,
        expression: expression,
        librarySuffix: librarySuffix,
      );
}
