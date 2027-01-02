import 'dart:async';

import 'package:ethan_utils/ethan_utils.dart';

import '../build/build_requester.dart';
import '../mac_status/mac_status_kind.dart';
import '../phone/daemon_events_follower.dart';
import '../phone/deploy_http_client.dart';
import '../phone/status_from_home_server.dart';
import '../phone/synced_status.dart';
import '../projects/workbench_project.dart';
import 'flutter_run_device.dart';
import 'local_run_controls.dart';
import 'local_run_key.dart';
import 'local_run_registry.dart';
import 'local_run_state.dart';

const _log = ELogger('SyncedLocalRuns');

/// The Mac's local runs on the phone: what each is doing comes from the synced
/// database, the log of an open one from the Mac as it grows, and commands go to
/// the Mac.
class SyncedLocalRunRegistry({
  required final SyncedStatus syncedStatus,
  required final StatusFromHomeServer statusUpdates,
  required final DeployServerClient server,
}) implements LocalRunRegistry {
  Map<LocalRunKey, LocalRunState> _states = const {};
  final Map<LocalRunKey, _SyncedLocalRun> _runs = {};
  final _changes = StreamController<void>.broadcast();
  final _stateUpdates = StreamController<LocalRunState>.broadcast();
  StreamSubscription<void>? _statusChanges;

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
  LocalRunControls controlsFor(LocalRunKey runKey) =>
      _runs.putIfAbsent(runKey, () => _SyncedLocalRun(this, runKey));

  void startListening() {
    _statusChanges ??= statusUpdates
        .changes({MacStatusKind.localRuns}, pollEvery: Duration.zero)
        .listen((_) => unawaited(_readStates()));
    unawaited(_readStates());
  }

  Future<void> _readStates() async {
    final List<LocalRunState> runStates;
    try {
      runStates = await syncedStatus.localRuns();
    } catch (error) {
      // The project list says what is missing.
      _log.log('Could not read the local runs: $error');
      return;
    }
    if (_stateUpdates.isClosed) return;
    final Map<LocalRunKey, LocalRunState> previousStates = _states;
    _states = {
      for (final runState in runStates) ?runState.runKey: runState,
      // The Mac lists every run it owns, so one it no longer lists has ended.
      for (final MapEntry(:key, value: ended) in previousStates.entries)
        if (!runStates.any((runState) => runState.runKey == key))
          key: ended.copyWith(
            status: LocalRunStatus.idle,
            readyForKeyCommands: false,
            reattached: false,
          ),
    };
    for (final MapEntry(:key, value: runState) in _states.entries) {
      if (previousStates[key]?.sameRowChromeAs(runState) == true &&
          previousStates[key]?.infoLogs == runState.infoLogs) {
        continue;
      }
      _changes.add(null);
      _stateUpdates.add(runState);
    }
  }

  Future<void> close() async {
    await _statusChanges?.cancel();
    await _changes.close();
    await _stateUpdates.close();
  }
}

class _SyncedLocalRun(
  final SyncedLocalRunRegistry _registry,
  final LocalRunKey _runKey,
) implements LocalRunControls {
  /// As last heard from the Mac. Logs are not synced.
  String _liveLog = '';

  @override
  LocalRunState get state =>
      _registry.stateFor(_runKey).copyWith(log: _liveLog);

  @override
  bool get isActive => state.status.isActive;

  /// Follows the log on the Mac for as long as it is listened to.
  @override
  Stream<LocalRunState> get updates {
    late final StreamController<LocalRunState> updates;
    late final StreamSubscription<LocalRunState> statusUpdates;
    final logEvents = DaemonEventsFollower<LocalRunState>(
      name: 'Local run log',
      open: _registry.server.watchLocalRunEvents,
      onEvent: (heard) {
        if (heard.runKey != _runKey || heard.log == _liveLog) return;
        _liveLog = heard.log;
        updates.add(state);
      },
    );
    updates = StreamController(
      onListen: () {
        statusUpdates = _registry.stateUpdates
            .where((runState) => runState.runKey == _runKey)
            .listen((_) => updates.add(state));
        logEvents.start();
      },
      onCancel: () {
        logEvents.stop();
        return statusUpdates.cancel();
      },
    );
    return updates.stream;
  }

  /// What the Mac answers is not shown: the same comes down a moment later.
  Future<void> _command(
    Future<LocalRunState> Function({
      required String projectId,
      required String deviceKey,
    })
    send,
  ) => _registry.statusUpdates.untilEffectArrives({
    MacStatusKind.localRuns,
  }, () => send(projectId: _runKey.projectId, deviceKey: _runKey.deviceKey));

  @override
  Future<void> start(
    WorkbenchProject project, {
    required FlutterRunDevice device,
    String requestedBy = BuildRequester.workbenchApp,
  }) => _command(_registry.server.startLocalRun);

  @override
  Future<void> stop() => _command(_registry.server.stopLocalRun);

  @override
  Future<void> reload() => _command(_registry.server.reloadLocalRun);

  @override
  Future<void> restart() => _command(_registry.server.restartLocalRun);

  @override
  Future<void> rebuild({String requestedBy = BuildRequester.workbenchApp}) =>
      _command(_registry.server.rebuildLocalRun);

  @override
  Future<void> setInfoLogs(bool enabled) => _command(
    ({required projectId, required deviceKey}) =>
        _registry.server.setLocalRunInfoLogs(
          projectId: projectId,
          deviceKey: deviceKey,
          enabled: enabled,
        ),
  );

  @override
  Future<String> evaluateInApp(String expression, {String? librarySuffix}) =>
      _registry.server.evaluateInLocalRun(
        projectId: _runKey.projectId,
        deviceKey: _runKey.deviceKey,
        expression: expression,
        librarySuffix: librarySuffix,
      );
}
