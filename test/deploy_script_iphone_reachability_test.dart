import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/ruby_deploy_executor.dart';
import 'package:workbench/projects/deploy_source_hasher.dart';
import 'package:workbench/projects/workbench_project.dart';
import 'package:workbench/tooling/homebrew_ruby.dart';

/// Runs the real `deploy.rb ios` against a fake `flutter`, whose device list
/// says whether the iPhone is in reach, and a fake `xcrun` that logs installs.
void main() {
  late Directory scratch;
  late Directory app;
  late File installs;

  setUp(() {
    scratch = Directory.systemTemp.createTempSync('deploy_iphone_');
    addTearDown(() => scratch.deleteSync(recursive: true));
    app = Directory(path.join(scratch.path, 'sample'))..createSync();
    installs = File(path.join(scratch.path, 'installs'));
    File(path.join(app.path, 'pubspec.yaml'))
        .writeAsStringSync('name: sample\n');
    File(path.join(app.path, 'lib/main.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync('one');
  });

  Future<ProcessResult> deploy({
    required bool phoneInReach,
    bool installFails = false,
    bool fromInstall = false,
    bool deviceCheckKilled = false,
  }) async {
    final devices = jsonEncode([
      {'id': 'macos', 'targetPlatform': 'darwin', 'emulator': false},
      {'id': 'SIMULATOR', 'targetPlatform': 'ios', 'emulator': true},
      if (phoneInReach)
        {'id': 'PHONE', 'targetPlatform': 'ios', 'emulator': false},
    ]);
    final fakes = {
      'flutter':
          '''
#!/bin/bash
[ "\$1" = devices ] && ${deviceCheckKilled ? r'kill -KILL $$' : "echo '$devices'"}
[ "\$1" = build ] && mkdir -p build/ios/iphoneos/Runner.app
exit 0
''',
      'xcrun':
          '''
#!/bin/bash
echo "\$@" >> '${installs.path}'
exit ${installFails ? 1 : 0}
''',
    };
    for (final MapEntry(key: name, value: script) in fakes.entries) {
      final fake = File(path.join(scratch.path, 'bin', name))
        ..createSync(recursive: true)
        ..writeAsStringSync(script);
      await Process.run('chmod', ['+x', fake.path]);
    }
    return Process.run(
      HomebrewRuby.executable,
      [
        File('deploy.rb').absolute.path,
        'ios',
        if (fromInstall) '--from-install',
      ],
      workingDirectory: app.path,
      environment: {'PATH': '${path.join(scratch.path, 'bin')}:/usr/bin:/bin'},
    );
  }

  Future<DeploySourceStatus> sourceStatus() => DeploySourceHasher.statusFor(
    projectPath: app.path,
    platform: DeployPlatform.ios,
  );

  test('with no iPhone in reach it builds and installs nothing', () async {
    final result = await deploy(phoneInReach: false);

    expect(result.exitCode, DeployScriptRunner.notOnPhoneExitStatus);
    expect(result.stdout, contains('not on the home network'));
    expect(installs.existsSync(), isFalse);
    expect(await sourceStatus(), DeploySourceStatus.neverDeployed);
  });

  test('the build it kept installs once the iPhone is back', () async {
    await deploy(phoneInReach: false);
    final stillAway = await deploy(phoneInReach: false, fromInstall: true);
    expect(stillAway.exitCode, DeployScriptRunner.notOnPhoneExitStatus);

    final home = await deploy(phoneInReach: true, fromInstall: true);

    expect(home.exitCode, 0, reason: '${home.stderr}');
    expect(installs.readAsStringSync(), contains('--device PHONE'));
    expect(await sourceStatus(), DeploySourceStatus.unchanged);
  });

  test('a device check killed by a signal names the signal', () async {
    final result = await deploy(phoneInReach: true, deviceCheckKilled: true);

    expect(result.exitCode, 1, reason: '${result.stdout}');
    expect(result.stderr, contains('SIGKILL'));
  });

  test(
    'an install that fails with the iPhone in reach is still a failure',
    () async {
      final result = await deploy(phoneInReach: true, installFails: true);

      expect(result.exitCode, 1, reason: '${result.stdout}');
      expect(result.stderr, contains('Install failed'));
      expect(await sourceStatus(), DeploySourceStatus.neverDeployed);
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );
}
