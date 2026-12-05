import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/foundation.dart';

import 'mac_power_reading.dart';

const _log = ELogger('MacPowerMonitor');

/// Streams `powermetrics` sampled every 15 seconds (each reading is the
/// average over that window) and publishes the latest reading, with the
/// CPU speed limit from `pmset -g therm` polled on the same interval.
///
/// Needs the sudoers entry from `scripts/install_powermetrics_sudoers.sh`;
/// without it `sudo -n` exits at once and [reading] carries the reason.
class MacPowerMonitor() {
  final ValueNotifier<MacPowerReading> reading = ValueNotifier(
    const MacPowerReading(),
  );
  Process? _powermetricsProcess;
  Timer? _speedLimitTimer;

  Future<void> start() async {
    final Process powermetricsProcess = await Process.start('sudo', [
      '-n',
      '/usr/bin/powermetrics',
      '--samplers',
      'cpu_power,thermal',
      '-i',
      '15000',
    ]);
    _powermetricsProcess = powermetricsProcess;
    _speedLimitTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => unawaited(_readCpuSpeedLimit()),
    );
    unawaited(_readCpuSpeedLimit());
    final StringBuffer errorOutput = StringBuffer();
    powermetricsProcess.stderr
        .transform(utf8.decoder)
        .listen(errorOutput.write);
    powermetricsProcess.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) => reading.value = reading.value.afterLine(line));
    final int exitCode = await powermetricsProcess.exitCode;
    if (_powermetricsProcess == null) return;
    final String reason =
        'powermetrics exited ($exitCode): ${errorOutput.toString().trim()}';
    _log.log(reason);
    _speedLimitTimer?.cancel();
    reading.value = MacPowerReading(unavailableReason: reason);
  }

  Future<void> _readCpuSpeedLimit() async {
    final ProcessResult pmsetResult = await Process.run('pmset', [
      '-g',
      'therm',
    ]);
    if (_powermetricsProcess == null) return;
    reading.value = reading.value.afterPmsetOutput(
      pmsetResult.stdout as String,
    );
  }

  void dispose() {
    _speedLimitTimer?.cancel();
    _powermetricsProcess?.kill();
    _powermetricsProcess = null;
    reading.dispose();
  }
}
