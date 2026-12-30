import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/deploy/deploy.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/deploy/ruby_deploy_executor.dart';

void main() {
  test(
    'durable runner builds once and reuses the same staged path on retry',
    () async {
      final scratch = await Directory.systemTemp.createTemp(
        'staged_deploy_test_',
      );
      addTearDown(() => scratch.delete(recursive: true));
      final script = File('${scratch.path}/fake_deploy.rb');
      await script.writeAsString(r'''
      require 'fileutils'
      marker = 'attempts'
      mode = ARGV[1]
      artifact = ARGV[2]
      File.open(marker, 'a') { |file| file.puts("#{mode}:#{artifact}") }
      case mode
      when '--stage-build'
        Dir.mkdir(artifact)
      when '--install-artifact'
        abort 'staged directory missing' unless File.directory?(artifact)
        exit 1 if File.readlines(marker).length == 2
      else
        abort 'unexpected mode'
      end
    ''');

      final runner = DeployScriptRunner(stageBuilds: true);
      Future<int> run(String id, Deploy deploy) => runner.runDeploy(
        deployRbPath: script.path,
        projectPath: scratch.path,
        platform: DeployPlatform.macos,
        force: false,
        deploy: deploy,
        onOutput: (_) {},
        exitCodePath: '${scratch.path}/deploy_exit_$id.txt',
        logPath: '${scratch.path}/deploy_log_$id.txt',
      );

      const original = '1000-aaaaaa';
      expect(
        await run(original, Deploy.full(platform: DeployPlatform.macos)),
        1,
      );
      expect(
        await run(
          '2000-bbbbbb',
          Deploy.retryingInstall(
            platform: DeployPlatform.macos,
            stagedFromJobId: original,
          ),
        ),
        0,
      );

      final artifact = '${scratch.path}/deploy_exit_$original.txt.artifact';
      expect(await File('${scratch.path}/attempts').readAsLines(), [
        '--stage-build:$artifact',
        '--install-artifact:$artifact',
        '--install-artifact:$artifact',
      ]);
      expect(Directory(artifact).existsSync(), isFalse);
    },
  );
}
