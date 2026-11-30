import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/foundation.dart';

import 'mac_power_reading.dart';

const _log = ELogger('MacPowerMonitor');

/// Streams `powermetrics` sampled every 15 seconds (each reading is the
/// average over that window) and publishes the latest reading.
///
/// Needs the sudoers entry from `scripts/install_powermetrics_sudoers.sh`;
/// without it `sudo -n` exits at once and [reading] carries the reason.
class MacPowerMonitor() {
  final ValueNotifier<MacPowerReading> reading = ValueNotifier(
    const MacPowerReading(),
  );
  Process? _powermetricsProcess;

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
    reading.value = MacPowerReading(unavailableReason: reason);
  }

  void dispose() {
    _powermetricsProcess?.kill();
    _powermetricsProcess = null;
    reading.dispose();
  }
}
