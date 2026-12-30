import 'dart:convert';
import 'dart:io';

import 'package:ethan_utils/ethan_utils.dart';

import 'me_sim_iphone_simulator.dart';

const _log = ELogger('SimulatorRuntimeCleanup');

/// Deletes the simulator runtimes nothing here runs on, which Xcode otherwise
/// keeps after every update, at several GB each. Xcode can download them again.
///
/// Kept: the runtime meSim is on, any runtime with a booted device, and the
/// newest watchOS runtime (the watch apps have no simulator of their own to
/// name one). While no meSim exists, every iOS runtime is kept.
class const SimulatorRuntimeCleanup() {
  static const _timeBetweenRuns = Duration(days: 1);
  static const _iosPlatform = 'com.apple.platform.iphonesimulator';
  static const _watchPlatform = 'com.apple.platform.watchsimulator';

  /// Cleans up now and then daily for as long as the process lives.
  void runDaily() {
    Future<void> runLoggingFailure() async {
      try {
        await _deleteUnusedRuntimes();
      } on Exception catch (error) {
        _log.log('Simulator runtime cleanup failed: $error');
      }
    }

    runLoggingFailure();
    Stream<void>.periodic(_timeBetweenRuns).listen((_) => runLoggingFailure());
  }

  Future<void> _deleteUnusedRuntimes() async {
    final runtimesById = await _simctlJson(['runtime', 'list', '-j']);
    final deviceList = await _simctlJson(['list', 'devices', '-j']);
    final unused = unusedRuntimeIds(
      runtimesById: runtimesById,
      devicesByRuntime: deviceList['devices'] as Map<String, dynamic>,
    );
    for (final imageId in unused) {
      final runtime = runtimesById[imageId] as Map<String, dynamic>;
      _log.log(
        'Deleting unused simulator runtime ${runtime['runtimeIdentifier']}',
      );
      await _simctl(['runtime', 'delete', imageId]);
    }
  }

  /// The disk image ids to delete, from what `simctl runtime list -j` and the
  /// `devices` of `simctl list devices -j` report.
  List<String> unusedRuntimeIds({
    required Map<String, dynamic> runtimesById,
    required Map<String, dynamic> devicesByRuntime,
  }) {
    bool hasDevice(Object? runtimeId, bool Function(Map<String, dynamic>) test) =>
        (devicesByRuntime[runtimeId] as List<dynamic>? ?? const [])
            .cast<Map<String, dynamic>>()
            .any(test);
    bool isMeSim(Map<String, dynamic> device) =>
        device['name'] == MeSimIphoneSimulator.simulatorName;

    final meSimExists = devicesByRuntime.keys.any(
      (runtimeId) => hasDevice(runtimeId, isMeSim),
    );
    final runtimes = runtimesById.map(
      (imageId, runtime) => MapEntry(imageId, runtime as Map<String, dynamic>),
    );
    final watchVersions =
        [
          for (final runtime in runtimes.values)
            if (runtime['platformIdentifier'] == _watchPlatform)
              runtime['version'] as String,
        ]..sort(_compareVersions);

    return [
      for (final MapEntry(key: imageId, value: runtime) in runtimes.entries)
        if (runtime['deletable'] == true &&
            !hasDevice(
              runtime['runtimeIdentifier'],
              (device) => isMeSim(device) || device['state'] == 'Booted',
            ) &&
            !(runtime['platformIdentifier'] == _iosPlatform && !meSimExists) &&
            !(runtime['platformIdentifier'] == _watchPlatform &&
                runtime['version'] == watchVersions.last))
          imageId,
    ];
  }

  static int _compareVersions(String left, String right) {
    final leftParts = left.split('.').map(int.parse).toList();
    final rightParts = right.split('.').map(int.parse).toList();
    for (
      var index = 0;
      index < leftParts.length && index < rightParts.length;
      index++
    ) {
      if (leftParts[index] != rightParts[index]) {
        return leftParts[index] - rightParts[index];
      }
    }
    return leftParts.length - rightParts.length;
  }

  Future<Map<String, dynamic>> _simctlJson(List<String> arguments) async =>
      jsonDecode(await _simctl(arguments)) as Map<String, dynamic>;

  Future<String> _simctl(List<String> arguments) async {
    final simctlResult = await Process.run('xcrun', ['simctl', ...arguments]);
    if (simctlResult.exitCode != 0) {
      throw ProcessException(
        'xcrun simctl',
        arguments,
        (simctlResult.stderr as String).trim(),
        simctlResult.exitCode,
      );
    }
    return simctlResult.stdout as String;
  }
}
