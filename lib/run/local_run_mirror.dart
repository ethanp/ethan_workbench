import 'dart:async';
import 'dart:convert';

import 'package:path/path.dart' as path;

import '../workbench_state/workbench_state_folder.dart';
import 'local_run_key.dart';
import 'local_run_state.dart';

/// Mirrors live local-run logs into [WorkbenchStateFolder] for coding agents
/// and other tools to read from disk.
abstract final class LocalRunMirror() {
  static final Map<LocalRunKey, Timer> _statusDebounce = {};
  static final Map<LocalRunKey, LocalRunState> _pendingStatus = {};

  static String logRelativePath(LocalRunKey runKey) =>
      path.join('local_runs', '${runKey.fileName}.log');

  static String statusRelativePath(LocalRunKey runKey) =>
      path.join('local_runs', '${runKey.fileName}_status.json');

  static Future<void> clearLog(LocalRunKey runKey) =>
      WorkbenchStateFolder.write(logRelativePath(runKey), '');

  static Future<void> appendLog(LocalRunKey runKey, String chunk) async {
    if (chunk.isEmpty) return;
    await WorkbenchStateFolder.write(
      logRelativePath(runKey),
      chunk,
      append: true,
    );
  }

  /// Debounced status sidecar (no full log — see [logRelativePath]).
  static void scheduleStatus(LocalRunKey runKey, LocalRunState state) {
    _pendingStatus[runKey] = state;
    _statusDebounce[runKey]?.cancel();
    _statusDebounce[runKey] = Timer(const Duration(milliseconds: 150), () {
      final pending = _pendingStatus.remove(runKey);
      _statusDebounce.remove(runKey);
      if (pending == null) return;
      unawaited(writeStatus(runKey, pending));
    });
  }

  static Future<void> writeStatus(
    LocalRunKey runKey,
    LocalRunState state,
  ) async {
    final flutterException = state.flutterException;
    final payload = <String, Object?>{
      'kind': 'local_run',
      'updatedAt': DateTime.now().toIso8601String(),
      'status': state.status.name,
      'projectId': state.projectId,
      'projectName': state.projectName,
      'projectPath': state.projectPath,
      'deviceKey': state.deviceKey,
      'deviceLabel': state.deviceLabel,
      'readyForKeyCommands': state.readyForKeyCommands,
      'errorMessage': state.errorMessage,
      'exitCode': state.exitCode,
      'logFile': logRelativePath(runKey),
      'logLength': state.log.length,
      if (flutterException != null)
        'flutterException': {
          'widget': flutterException.widget,
          'displayLocation': flutterException.displayLocation,
          'library': flutterException.library,
          'assertion': flutterException.assertion,
          'promptText': flutterException.promptText,
        },
    };
    await WorkbenchStateFolder.write(
      statusRelativePath(runKey),
      const JsonEncoder.withIndent('  ').convert(payload),
    );
  }
}
