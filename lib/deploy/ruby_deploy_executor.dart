import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../run/os_process_tree.dart';
import '../tooling/flutter_tool_environment.dart';
import '../tooling/homebrew_ruby.dart';
import 'deploy.dart';
import 'deploy_platform.dart';

/// Runs `deploy.rb <ios|macos>` for a project and streams build output.
class DeployScriptRunner({final bool? stageBuilds}) {
  bool get stagesBuilds =>
      stageBuilds ?? Platform.environment['WORKBENCH_STAGED_DEPLOYS'] == '1';

  /// `deploy.rb` ends with this when it built the app but could see no iPhone
  /// to install it on.
  static const notOnPhoneExitStatus = 3;

  String? stagedArtifactDirectory(String? exitCodePath, Deploy deploy) {
    if (exitCodePath == null ||
        !stagesBuilds ||
        deploy.installStep.existingBuild) {
      return null;
    }
    return '$exitCodePath.artifact';
  }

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
    final stagedFromJobId = deploy.stagedFromJobId;
    if (stagedFromJobId != null &&
        (exitCodePath == null ||
            !deploy.installStep.existingBuild ||
            !RegExp(r'^\d+-[a-f0-9]{6}$').hasMatch(stagedFromJobId))) {
      throw ArgumentError('Invalid staged install retry');
    }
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
      final stagedDirectory = stagedArtifactDirectory(exitCodePath, deploy);
      if (durableLog != null) {
        await File(durableLog).writeAsString('');
      }
      process = await Process.start(
        '/bin/bash',
        [
          '-c',
          _durableWrapper(keepLog: durableLog != null),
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
          'WORKBENCH_DEPLOY_JOB_ID': ?RegExp(
            r'deploy_exit_(\d+-[a-f0-9]+)\.txt$',
          ).firstMatch(exitCodePath)?.group(1),
          'LOG_FILE': ?durableLog,
          'ARTIFACT_DIR': ?stagedDirectory,
          if (stagedFromJobId != null) ...{
            'RETRY_ARTIFACT_ID': stagedFromJobId,
            'RETRY_ARTIFACT_DIR': path.join(
              path.dirname(exitCodePath),
              'deploy_exit_$stagedFromJobId.txt.artifact',
            ),
          },
          'DEPLOY_RUBY': HomebrewRuby.executable,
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

  String _durableWrapper({required bool keepLog}) {
    const deployment = r"""
run_deploy() {
  if [ -n "$RETRY_ARTIFACT_DIR" ]; then
    printf 'DEPLOY_RETRY_ARTIFACT:%s\n' "$RETRY_ARTIFACT_ID"
    "$DEPLOY_RUBY" "$1" "$2" --install-artifact "$RETRY_ARTIFACT_DIR" || return $?
    rm -rf "$RETRY_ARTIFACT_DIR"
    return 0
  fi
  if [ -z "$ARTIFACT_DIR" ]; then
    "$DEPLOY_RUBY" "$@"
    return $?
  fi
  "$DEPLOY_RUBY" "$@" --stage-build "$ARTIFACT_DIR" || return $?
  if [ ! -d "$ARTIFACT_DIR" ]; then
    return 0
  fi
  # Kept only when the install fails, for Install again.
  "$DEPLOY_RUBY" "$1" "$2" --install-artifact "$ARTIFACT_DIR" || return $?
  rm -rf "$ARTIFACT_DIR"
}
""";
    const finish = r'printf %s "$ec" > "$EXIT_FILE"; exit "$ec"';
    final invoke = keepLog
        ? r'run_deploy "$0" "$@" 2>&1 | tee -a "$LOG_FILE"; ec=${PIPESTATUS[0]}'
        : r'run_deploy "$0" "$@"; ec=$?';
    return '$deployment$invoke; $finish';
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
