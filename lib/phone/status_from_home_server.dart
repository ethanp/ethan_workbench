import 'dart:async';

import 'package:clock/clock.dart';
import 'package:ethan_utils/ethan_utils.dart';

import '../mac_status/mac_status_kind.dart';
import '../mac_status/status_updates.dart';
import 'deploy_http_client.dart';
import 'last_known_status.dart';
import 'synced_workbench_data.dart';

const _log = ELogger('StatusFromHomeServer');

/// How often an open screen has the Mac work out a kind it shows. What the Mac
/// notices by itself, as deploys and local runs, still has it asked: that is
/// how the phone finds out that the Mac has gone.
extension on MacStatusKind {
  Duration get askedEvery => switch (this) {
    MacStatusKind.releaseTrain => const Duration(seconds: 5),
    MacStatusKind.agents ||
    MacStatusKind.plans ||
    MacStatusKind.deployQueue ||
    MacStatusKind.localRuns ||
    MacStatusKind.heldCheckouts => const Duration(seconds: 15),
    MacStatusKind.projects ||
    MacStatusKind.repos ||
    MacStatusKind.slowChecks ||
    // Costs the Mac a couple of seconds of work.
    MacStatusKind.factory => const Duration(seconds: 30),
    MacStatusKind.backups => const Duration(minutes: 1),
  };
}

/// Has the Mac publish what the phone's open screens show, and tells them when
/// it has come down. Screens that are not on top, and the app while it is not on
/// screen, ask nothing and still hear of what comes down.
class StatusFromHomeServer({
  required final DeployServerClient _server,
  required final SyncedWorkbenchData _syncedData,
  required final LastKnownStatusWatch _lastKnownStatus,
}) implements StatusUpdates {
  /// Soon, so that the strip goes once the Mac is back.
  static const _askAgainAfterFailure = Duration(seconds: 10);

  /// A command's effect is normally here well within this. Without one there is
  /// nothing to wait for.
  static const _effectArrivesWithin = Duration(seconds: 3);

  /// How many open screens show each kind.
  final Map<MacStatusKind, int> _showingCounts = {};
  final Map<MacStatusKind, DateTime> _askAt = {};
  Timer? _nextAsk;
  bool _isAsking = false;
  bool _isAppOnScreen = true;
  bool _isClosed = false;

  @override
  Stream<void> changes(
    Set<MacStatusKind> kinds, {
    bool withDeployHistory = false,
    required Duration pollEvery,
  }) => _syncedData.changes.where(
    (change) =>
        change.kinds.any(kinds.contains) ||
        (withDeployHistory && change.inDeployHistory),
  );

  @override
  bool get readsFromMac => false;

  @override
  DateTime get asOf => _lastKnownStatus.value?.asOf ?? clock.now();

  @override
  void startShowing(Set<MacStatusKind> kinds) {
    for (final kind in kinds) {
      _showingCounts.update(kind, (count) => count + 1, ifAbsent: () => 1);
      _askAt.remove(kind);
    }
    _scheduleNextAsk();
  }

  @override
  void stopShowing(Set<MacStatusKind> kinds) {
    for (final kind in kinds) {
      final int stillShowing = _showingCounts[kind]! - 1;
      if (stillShowing == 0) {
        _showingCounts.remove(kind);
      } else {
        _showingCounts[kind] = stillShowing;
      }
    }
    _scheduleNextAsk();
  }

  /// Asks nothing until [resume].
  void pause() {
    _isAppOnScreen = false;
    _scheduleNextAsk();
  }

  void resume() {
    _isAppOnScreen = true;
    _askAt.clear();
    _scheduleNextAsk();
  }

  void _scheduleNextAsk() {
    _nextAsk?.cancel();
    if (_isAsking || _isClosed || !_isAppOnScreen || _showingCounts.isEmpty) {
      return;
    }
    final DateTime now = clock.now();
    final DateTime soonest = _showingCounts.keys
        .map((kind) => _askAt[kind] ?? now)
        .reduce((left, right) => left.isBefore(right) ? left : right);
    final Duration wait = soonest.difference(now);
    // Never at once: screens start showing one after another in one frame.
    _nextAsk = Timer(wait.isNegative ? Duration.zero : wait, _askForWhatIsDue);
  }

  Future<void> _askForWhatIsDue() async {
    final DateTime now = clock.now();
    final Set<MacStatusKind> due = {
      for (final kind in _showingCounts.keys)
        if (_askAt[kind]?.isAfter(now) != true) kind,
    };
    for (final kind in due) {
      _askAt[kind] = now.add(kind.askedEvery);
    }
    _isAsking = true;
    try {
      await _server.refreshStatus(due);
    } catch (error) {
      _log.log('Could not ask the Mac for its status: $error');
      final DateTime again = clock.now().add(_askAgainAfterFailure);
      for (final kind in due) {
        _askAt[kind] = again;
      }
    } finally {
      _isAsking = false;
      _scheduleNextAsk();
    }
  }

  @override
  Future<void> refresh(Set<MacStatusKind> kinds) async {
    try {
      await _server.refreshStatus(kinds);
    } catch (error) {
      _log.log('Could not refresh the Mac status: $error');
    }
  }

  /// Carries out [command], then waits a little for what it did to [kinds] to
  /// come down, so that whoever asked does not see the state from before.
  Future<T> untilEffectArrives<T>(
    Set<MacStatusKind> kinds,
    Future<T> Function() command,
  ) async {
    final effect = Completer<void>();
    final StreamSubscription<void> arriving =
        changes(kinds, pollEvery: Duration.zero).listen((_) {
          if (!effect.isCompleted) effect.complete();
        });
    try {
      final T outcome = await command();
      await refresh(kinds);
      await effect.future.timeout(_effectArrivesWithin, onTimeout: () {});
      return outcome;
    } finally {
      unawaited(arriving.cancel());
    }
  }

  void close() {
    _isClosed = true;
    _nextAsk?.cancel();
  }
}
