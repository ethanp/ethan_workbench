import 'dart:io';

import 'package:ethan_workbench/deploy/deploy_install_retry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

/// Runs the real `deploy.rb` install-with-retry against a fake `flutter`, then
/// reads its output with the Dart parser. The two sides share nothing but the
/// text of the attempt header and failure lines, so this is what notices if
/// either one changes them.
void main() {
  late Directory scratch;

  setUp(() async {
    scratch = await Directory.systemTemp.createTemp('install_contract_');
  });

  tearDown(() async {
    if (await scratch.exists()) await scratch.delete(recursive: true);
  });

  /// A `flutter` that fails its first [failingAttempts] runs with a network
  /// error, then installs fine.
  Future<String> runInstall({required int failingAttempts}) async {
    final fakeBin = Directory(path.join(scratch.path, 'bin'))..createSync();
    final fakeFlutter = File(path.join(fakeBin.path, 'flutter'));
    final attemptCounter = path.join(scratch.path, 'attempts');
    fakeFlutter.writeAsStringSync('''
#!/bin/bash
attempts=\$(( \$(cat "$attemptCounter" 2>/dev/null || echo 0) + 1 ))
echo \$attempts > "$attemptCounter"
echo "Installing page.example.app to Phone..."
if [ \$attempts -le $failingAttempts ]; then
  echo "Error: Unable to connect to the device over the network: timed out"
  exit 1
fi
echo "Deployed"
''');
    await Process.run('chmod', ['+x', fakeFlutter.path]);

    final scriptRun = await Process.run(
      'ruby',
      [
        '-e',
        'require "open3"; load "deploy.rb"; '
            'IosInstall.new.send(:install_with_retry, "FAKE-DEVICE")',
      ],
      environment: {'PATH': '${fakeBin.path}:${Platform.environment['PATH']}'},
    );
    expect(scriptRun.exitCode, 0, reason: '${scriptRun.stderr}');
    return scriptRun.stdout as String;
  }

  test(
    'a first attempt that fails then works is read back as a retry',
    () async {
      final installOutput = await runInstall(failingAttempts: 1);

      final retries = DeployInstallRetry.allIn(installOutput);

      expect(retries, hasLength(1));
      expect(retries.single.failedAttempt, 1);
      expect(retries.single.exitStatus, 1);
      expect(retries.single.reason, contains('timed out'));
      expect(retries.single.attemptOutput, isNot(contains('Deployed')));
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  test('an install that works first time reads back as no retry', () async {
    final installOutput = await runInstall(failingAttempts: 0);

    expect(DeployInstallRetry.allIn(installOutput), isEmpty);
    expect(installOutput, contains('── Install attempt 1 ──'));
  });
}
