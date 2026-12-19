import 'dart:convert';

import 'workbench_daemon_client.dart';

/// `workbench builds`: who holds each build lock and who waits for it.
class BuildLockCommands({
  required final WorkbenchDaemonClient daemonClient,
  required final void Function(String line) writeLine,
}) {
  Future<void> listBuildLocks() async {
    final response = await daemonClient.get('/builds');
    final payload = jsonDecode(response.body) as Map<String, dynamic>;
    final buildLocks = (payload['buildLocks'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    if (buildLocks.isEmpty) {
      writeLine('no build locks held');
      return;
    }
    for (final buildLock in buildLocks) {
      final holder = buildLock['holder'] as Map<String, dynamic>;
      writeLine(
        '${buildLock['label']}: held by ${holder['description']} '
        'for ${_elapsedSince(holder['heldSince'] as String)}',
      );
      for (final waiting in buildLock['waiting'] as List<dynamic>) {
        final waitingClaim = waiting as Map<String, dynamic>;
        writeLine(
          '  waiting: ${waitingClaim['description']} '
          'for ${_elapsedSince(waitingClaim['requestedAt'] as String)}',
        );
      }
    }
  }

  /// `m:ss`. Not ethan_utils: `lib/cli/` stays free of Flutter so it runs
  /// under plain `dart run`.
  String _elapsedSince(String isoTimestamp) {
    final Duration elapsed = DateTime.now().difference(
      DateTime.parse(isoTimestamp),
    );
    final String seconds = (elapsed.inSeconds % 60).toString().padLeft(2, '0');
    return '${elapsed.inMinutes}:$seconds';
  }
}
