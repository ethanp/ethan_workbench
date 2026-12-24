import 'dart:async';

import 'package:ethan_utils/ethan_utils.dart';

import '../build/build_locks.dart';
import 'local_run_controls.dart';
import 'local_run_key.dart';
import 'local_run_persistence.dart';
import 'local_run_slot.dart';
import 'local_run_state.dart';

/// Shared Mac/phone surface for concurrent local `flutter run`s.
abstract class LocalRunRegistry() {
  LocalRunControls controlsFor(LocalRunKey runKey);
  LocalRunState stateFor(LocalRunKey runKey);
  Stream<void> get changes;
  List<LocalRunState> get knownStates;
  int get activeCount;
  Stream<LocalRunState> get stateUpdates;
}

/// Mac companion: one [LocalRunSlot] per [LocalRunKey].
class MacLocalRunRegistry({
  required final BuildLocks _buildLocks,
  LocalRunPersistence? persistence,
}) implements LocalRunRegistry {
  final LocalRunPersistence _persistence = persistence ?? LocalRunPersistence();
  final Map<LocalRunKey, LocalRunSlot> _slots = {};
  final Map<LocalRunKey, StreamSubscription<LocalRunState>> _subscriptions = {};
  final Map<LocalRunKey, LocalRunState> _rowChrome = {};
  final _changes = StreamController<void>.broadcast();
  final _stateUpdates = StreamController<LocalRunState>.broadcast();

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Stream<LocalRunState> get stateUpdates => _stateUpdates.stream;

  @override
  List<LocalRunState> get knownStates =>
      _slots.values.mapL((slot) => slot.state);

  /// Runs a daemon restart would lose.
  List<LocalRunState> get startingRuns =>
      knownStates.whereL((run) => run.needsDaemonUntilUp);

  @override
  int get activeCount => _slots.values.where((slot) => slot.isActive).length;

  @override
  LocalRunState stateFor(LocalRunKey runKey) =>
      _slots[runKey]?.state ?? LocalRunState.idle;

  @override
  LocalRunControls controlsFor(LocalRunKey runKey) => _slotFor(runKey);

  LocalRunSlot _slotFor(LocalRunKey runKey) {
    final existingSlot = _slots[runKey];
    if (existingSlot != null) return existingSlot;
    final slot = LocalRunSlot(
      runKey: runKey,
      buildLocks: _buildLocks,
      persistence: _persistence,
    );
    _slots[runKey] = slot;
    _subscriptions[runKey] = slot.updates.listen((state) {
      final previousChrome = _rowChrome[runKey];
      if (previousChrome == null || !previousChrome.sameRowChromeAs(state)) {
        _rowChrome[runKey] = state;
        if (!_changes.isClosed) {
          _changes.add(null);
        }
      }
      if (!_stateUpdates.isClosed) {
        _stateUpdates.add(state);
      }
    });
    return slot;
  }

  Future<void> restorePersisted() async {
    final records = await _persistence.readAll();
    await Future.wait(
      records.mapL((record) => _slotFor(record.runKey).restorePersisted()),
    );
  }

  Future<void> dispose() async {
    for (final subscription in _subscriptions.values) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    await Future.wait(_slots.values.mapL((slot) => slot.dispose()));
    _slots.clear();
    await _changes.close();
    await _stateUpdates.close();
  }
}
