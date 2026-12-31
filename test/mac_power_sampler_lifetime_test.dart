@TestOn('mac-os')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/power/mac_power_monitor.dart';
import 'package:workbench/power/process_ending_with_app.dart';

void main() {
  test('a sampler ends when the app lets go of its stdin', () async {
    final shell = await startProcessEndingWithApp([
      '/bin/sh',
      '-c',
      r'echo $$; exec sleep 30',
    ]);
    final int samplerPid = int.parse(
      await shell.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .first,
    );

    await shell.stdin.close();

    // 128 + SIGTERM: the sampler was ended, not left to finish.
    expect(await shell.exitCode, 143);
    expect(Process.killPid(samplerPid, ProcessSignal.sigcont), isFalse);
  });

  test('a sampler that exits by itself reports its output and code', () async {
    final shell = await startProcessEndingWithApp([
      '/bin/sh',
      '-c',
      'echo no password >&2; exit 3',
    ]);
    final Future<String> errorOutput = shell.stderr
        .transform(utf8.decoder)
        .join();

    expect(await shell.exitCode, 3);
    expect(await errorOutput, 'no password\n');
    await shell.stdin.close();
  });

  test('only samplers whose app is gone count as leftovers', () {
    const sampler =
        '/usr/bin/powermetrics --samplers cpu_power,thermal -i 15000';
    expect(
      MacPowerMonitor.orphanedSamplerPids(
        '  101     1 sudo -n $sampler\n'
        '  102   900 sudo -n $sampler\n'
        '  103   102 $sampler\n'
        '  104     1 sudo -n /usr/bin/powermetrics --samplers disk\n'
        '  105     1 sudo -n $sampler\n',
      ),
      [101, 105],
    );
  });
}
