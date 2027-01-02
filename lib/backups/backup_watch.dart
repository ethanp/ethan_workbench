import 'dart:async';

import 'package:flutter/foundation.dart';

import '../deploy/deploy_trigger.dart';
import '../mac_status/mac_status_kind.dart';
import 'backup_report.dart';

/// The newest [BackupReport]. Tells its listeners at least every minute, which
/// keeps "19h ago" and the staleness checks current.
class BackupWatch({required final DeployTrigger trigger})
    extends ChangeNotifier {
  StreamSubscription<void>? _statusChanges;
  Timer? _ageTicker;
  var _disposed = false;

  /// Null until the first read succeeds; kept when a later one fails.
  BackupReport? get report => _report;
  BackupReport? _report;

  /// Why the newest read failed; null when it succeeded.
  Object? get loadError => _loadError;
  Object? _loadError;

  int get problemCount => _report?.problems.length ?? 0;

  void start() {
    const Duration minute = Duration(minutes: 1);
    _statusChanges = trigger.statusUpdates
        .changes({MacStatusKind.backups}, pollEvery: minute)
        .listen((_) => unawaited(load()));
    if (!trigger.statusUpdates.readsFromMac) {
      _ageTicker = Timer.periodic(minute, (_) => notifyListeners());
    }
    unawaited(load());
  }

  /// Has the Mac look at the backups now, for a pull to refresh.
  Future<void> refresh() async {
    await trigger.statusUpdates.refresh({MacStatusKind.backups});
    await load();
  }

  Future<void> load() async {
    try {
      final BackupReport report = await trigger.fetchBackupReport();
      if (_disposed) return;
      _report = report;
      _loadError = null;
    } catch (error) {
      if (_disposed) return;
      _loadError = error;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_statusChanges?.cancel());
    _ageTicker?.cancel();
    super.dispose();
  }
}
