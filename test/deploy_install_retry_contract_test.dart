import 'dart:io';

import 'package:workbench/deploy/deploy_install_retry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

/// Runs the real `deploy.rb` install-with-retry against a fake `xcrun`, then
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

  /// An `xcrun` that fails its first [failingAttempts] runs with a network
  /// error, then installs fine.
  Future<String> runInstall({required int failingAttempts}) async {
    final fakeBin = Directory(path.join(scratch.path, 'bin'))..createSync();
    final fakeXcrun = File(path.join(fakeBin.path, 'xcrun'));
    Directory(path.join(scratch.path, 'build/ios/iphoneos/Runner.app'))
        .createSync(recursive: true);
    final attemptCounter = path.join(scratch.path, 'attempts');
    fakeXcrun.writeAsStringSync('''
#!/bin/bash
attempts=\$(( \$(cat "$attemptCounter" 2>/dev/null || echo 0) + 1 ))
echo \$attempts > "$attemptCounter"
echo "\$@"
if [ \$attempts -le $failingAttempts ]; then
  echo "ERROR: Unable to connect to the device over the network: timed out"
  exit 1
fi
echo "App installed:"
''');
    await Process.run('chmod', ['+x', fakeXcrun.path]);

    final scriptRun = await Process.run(
      'ruby',
      [
        '-e',
        'require "open3"; load ARGV.first; '
            'IosInstall.new.send(:install_with_retry, "FAKE-DEVICE")',
        File('deploy.rb').absolute.path,
      ],
      workingDirectory: scratch.path,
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
      expect(retries.single.attemptOutput, isNot(contains('App installed:')));
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  test('an install that works first time reads back as no retry', () async {
    final installOutput = await runInstall(failingAttempts: 0);

    expect(DeployInstallRetry.allIn(installOutput), isEmpty);
    expect(installOutput, contains('── Install attempt 1 ──'));
  });

  test('the app goes on top of the one already there', () async {
    final installOutput = await runInstall(failingAttempts: 0);

    expect(
      installOutput,
      contains(
        'devicectl device install app --device FAKE-DEVICE '
        'build/ios/iphoneos/Runner.app',
      ),
    );
    expect(installOutput, isNot(contains('uninstall')));
  });
}
