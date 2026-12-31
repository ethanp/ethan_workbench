import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/foundation.dart';

import 'mac_power_reading.dart';
import 'process_ending_with_app.dart';

const _log = ELogger('MacPowerMonitor');

/// Streams `powermetrics` sampled every 15 seconds (each reading is the
/// average over that window) and publishes the latest reading, with the
/// CPU speed limit from `pmset -g therm` polled on the same interval.
/// `powermetrics` ends when this app does, however it ends.
///
/// Needs the sudoers entry from `scripts/install_powermetrics_sudoers.sh`;
/// without it `sudo -n` exits at once and [reading] carries the reason.
class MacPowerMonitor() {
  /// Must match the sudoers entry, which allows exactly this command.
  static const _samplerCommand = [
    'sudo',
    '-n',
    '/usr/bin/powermetrics',
    '--samplers',
    'cpu_power,thermal',
    '-i',
    '15000',
  ];

  /// The samplers in `ps -axo pid=,ppid=,command=` output whose app is gone:
  /// launchd (pid 1) has adopted their `sudo`. A running app's sampler has
  /// that app's shell as its parent, so it is not among them.
  static List<int> orphanedSamplerPids(String processList) {
    final RegExp orphanedSampler = RegExp(
      '^\\s*(\\d+)\\s+1\\s+${RegExp.escape(_samplerCommand.join(' '))}\$',
      multiLine: true,
    );
    return [
      for (final samplerLine in orphanedSampler.allMatches(processList))
        int.parse(samplerLine.group(1)!),
    ];
  }

  final ValueNotifier<MacPowerReading> reading = ValueNotifier(
    const MacPowerReading(),
  );
  Process? _samplerShell;
  Timer? _speedLimitTimer;
  var _isDisposed = false;

  Future<void> start() async {
    await _endOrphanedSamplers();
    if (_isDisposed) return;
    final Process samplerShell = await startProcessEndingWithApp(
      _samplerCommand,
    );
    if (_isDisposed) {
      unawaited(samplerShell.stdin.close());
      return;
    }
    _samplerShell = samplerShell;
    _speedLimitTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => unawaited(_readCpuSpeedLimit()),
    );
    unawaited(_readCpuSpeedLimit());
    final StringBuffer errorOutput = StringBuffer();
    samplerShell.stderr.transform(utf8.decoder).listen(errorOutput.write);
    samplerShell.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          if (_isDisposed) return;
          reading.value = reading.value.afterLine(line);
        });
    final int exitCode = await samplerShell.exitCode;
    if (_isDisposed) return;
    unawaited(samplerShell.stdin.close());
    final String reason =
        'powermetrics exited ($exitCode): ${errorOutput.toString().trim()}';
    _log.log(reason);
    _speedLimitTimer?.cancel();
    reading.value = MacPowerReading(unavailableReason: reason);
  }

  /// Samplers left by an app that did not end them. No `sudo` is needed: its
  /// real user is still the one who ran it, who may therefore signal it.
  Future<void> _endOrphanedSamplers() async {
    final ProcessResult processList = await Process.run('/bin/ps', [
      '-axo',
      'pid=,ppid=,command=',
    ]);
    for (final int samplerPid in orphanedSamplerPids(
      processList.stdout as String,
    )) {
      _log.log('Ending leftover powermetrics sampler $samplerPid');
      Process.killPid(samplerPid);
    }
  }

  Future<void> _readCpuSpeedLimit() async {
    final ProcessResult pmsetResult = await Process.run('pmset', [
      '-g',
      'therm',
    ]);
    if (_isDisposed) return;
    reading.value = reading.value.afterPmsetOutput(
      pmsetResult.stdout as String,
    );
  }

  void dispose() {
    _isDisposed = true;
    _speedLimitTimer?.cancel();
    unawaited(_samplerShell?.stdin.close());
    reading.dispose();
  }
}
