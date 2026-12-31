import 'dart:async';

import 'package:flutter/foundation.dart';

import '../deploy/deploy_trigger.dart';
import '../phone/deploy_http_client.dart';
import 'backup_report.dart';

/// The newest [BackupReport], reread every minute, which also keeps "19h ago"
/// and the staleness checks current.
class BackupWatch({required final DeployTrigger trigger})
    extends ChangeNotifier {
  Timer? _reportPoll;
  var _disposed = false;

  /// Null until the first read succeeds; kept when a later one fails.
  BackupReport? get report => _report;
  BackupReport? _report;

  /// Why the newest read failed; null when it succeeded.
  Object? get loadError => _loadError;
  Object? _loadError;

  int get problemCount => _report?.problems.length ?? 0;

  void start() {
    _reportPoll = Timer.periodic(
      const Duration(minutes: 1),
      (_) => unawaited(load()),
    );
    unawaited(load());
  }

  Future<void> load() async {
    try {
      final BackupReport report = await trigger.fetchBackupReport();
      if (_disposed) return;
      _report = report;
      _loadError = null;
    } on ServerRequestException catch (error) {
      if (_disposed) return;
      if (error.isUnauthorized) {
        _reportPoll?.cancel();
        await trigger.onUnauthorized?.call();
        return;
      }
      _loadError = error;
    } catch (error) {
      if (_disposed) return;
      _loadError = error;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _reportPoll?.cancel();
    super.dispose();
  }
}
