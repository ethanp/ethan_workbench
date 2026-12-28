import 'dart:convert';
import 'dart:io';

import '../run/os_process_tree.dart';
import '../tooling/flutter_tool_environment.dart';
import '../tooling/homebrew_ruby.dart';
import 'deploy.dart';
import 'deploy_platform.dart';

/// Runs `deploy.rb <ios|macos>` for a project and streams build output.
class DeployScriptRunner() {
  /// `deploy.rb` ends with this when it built the app but could see no iPhone
  /// to install it on.
  static const notOnPhoneExitStatus = 3;

  /// When [exitCodePath] is set, wraps ruby in bash so the exit code (and a
  /// durable [logPath] tee) survive workbench hot restart when the Dart
  /// [Process] handle is lost.
  Future<int> runDeploy({
    required String deployRbPath,
    required String projectPath,
    required DeployPlatform platform,
    required bool force,
    required Deploy deploy,
    required void Function(String chunk) onOutput,
    String? exitCodePath,
    String? logPath,
    void Function(int pid)? onStarted,
    void Function(Future<void> Function() cancel)? armCancel,
  }) async {
    var cancelRequested = false;
    int? startedPid;
    Future<void> cancel() async {
      cancelRequested = true;
      final pid = startedPid;
      if (pid == null) return;
      await pid.asOsProcessTree.killTillExit();
    }

    armCancel?.call(cancel);
    if (cancelRequested) return 130;

    final Process process;
    if (exitCodePath == null) {
      process = await Process.start(
        HomebrewRuby.executable,
        _rubyArguments(
          deployRbPath: deployRbPath,
          platform: platform,
          force: force,
          deploy: deploy,
        ),
        workingDirectory: projectPath,
        environment: flutterToolEnvironment()..['PYTHONUNBUFFERED'] = '1',
        includeParentEnvironment: false,
        runInShell: false,
      );
    } else {
      final durableLog = logPath;
      if (durableLog != null) {
        await File(durableLog).writeAsString('');
      }
      process = await Process.start(
        '/bin/bash',
        [
          '-c',
          // $0 is deploy.rb, $1 is the platform, and ${@:2} is flags from the install.
          durableLog == null
              ? '${HomebrewRuby.executable} "\$0" "\$1" \${@:2}; '
                    r'ec=$?; printf %s "$ec" > "$EXIT_FILE"; exit $ec'
              : '${HomebrewRuby.executable} "\$0" "\$1" \${@:2} 2>&1 | '
                    r'tee -a "$LOG_FILE"; '
                    r'ec=${PIPESTATUS[0]}; printf %s "$ec" > "$EXIT_FILE"; exit $ec',
          ..._rubyArguments(
            deployRbPath: deployRbPath,
            platform: platform,
            force: force,
            deploy: deploy,
          ),
        ],
        workingDirectory: projectPath,
        environment: {
          ...flutterToolEnvironment(),
          'PYTHONUNBUFFERED': '1',
          'EXIT_FILE': exitCodePath,
          'LOG_FILE': ?durableLog,
        },
        includeParentEnvironment: false,
        runInShell: false,
      );
    }

    startedPid = process.pid;
    onStarted?.call(process.pid);
    if (cancelRequested) {
      await process.pid.asOsProcessTree.killTillExit();
    }

    final stdoutSubscription = process.stdout
        .transform(utf8.decoder)
        .listen(onOutput);
    final stderrSubscription = process.stderr
        .transform(utf8.decoder)
        .listen(onOutput);

    try {
      return await process.exitCode;
    } finally {
      await stdoutSubscription.cancel();
      await stderrSubscription.cancel();
    }
  }

  List<String> _rubyArguments({
    required String deployRbPath,
    required DeployPlatform platform,
    required bool force,
    required Deploy deploy,
  }) {
    final arguments = [
      deployRbPath,
      platform.scriptArgument,
      if (force) '--force',
    ];
    deploy.install.addScriptArguments(arguments);
    return arguments;
  }
}
