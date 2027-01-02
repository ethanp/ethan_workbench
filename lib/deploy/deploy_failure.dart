import 'package:ethan_utils/headless.dart';

import 'deploy_install_retry.dart';
import 'deploy_log_error_summary.dart';
import 'install.dart';
import '../version_skew/known_names.dart';

/// Which part of a deploy failed. The install can be done again without
/// building; anything earlier needs the whole deploy again.
enum DeployFailureStep() {
  build,
  install,

  /// What another version wrote and this one does not know.
  unknown;

  /// `Build failed`, `Install failed`.
  String get failedLabel =>
      this == unknown ? 'Failed' : '$nameAsCapitalizedWords failed';
}

/// Why a deploy failed: the step, and one line a person can act on.
class const DeployFailure({
  required final DeployFailureStep step,
  required final String reason,
}) {
  static const reasonMissing = 'No reason in the log';

  static final _installOutput = RegExp(
    r'^(Installing (on|existing build on) iPhone|── Install attempt )|'
    r'^ruby .* --from-install',
    multiLine: true,
  );

  static final _toolPrefix = RegExp(
    r'^(✗\s*|error:\s*|xcodebuild: error:\s*|[\w ]+ \(Xcode\):\s*)+',
    caseSensitive: false,
  );

  /// Reads the failure out of a failed deploy's log. [log] may be only the
  /// log's tail. [stageDurations] holds the stages that completed, and is empty
  /// for deploys recorded before stage times were kept.
  factory fromLog(String log, {required Map<String, Duration> stageDurations}) {
    final bool installWasReached =
        stageDurations.containsKey('building') ||
        stageDurations.containsKey(InstallStep.phaseId) ||
        _installOutput.hasMatch(log);
    return DeployFailure(
      step: installWasReached
          ? DeployFailureStep.install
          : DeployFailureStep.build,
      reason: _reasonIn(log),
    );
  }

  static String _reasonIn(String log) {
    final String? specificError = DeployLogErrorSummary.specificError(log);
    if (specificError == null) return reasonMissing;
    // deploy.rb's own "Install failed" says nothing the step does not; the
    // first attempt's output names the cause.
    if (specificError.startsWith('Install failed')) {
      return DeployInstallRetry.allIn(log).lastOrNull?.reason ??
          DeployLogErrorSummary.specificError(
            log.replaceAll(RegExp('^Install failed.*', multiLine: true), ''),
          ) ??
          reasonMissing;
    }
    final String reason = specificError
        .trim()
        .replaceFirst(_toolPrefix, '')
        .replaceFirst(RegExp(r':$'), '');
    return reason.isEmpty ? reasonMissing : reason;
  }

  factory fromJson(Map<String, dynamic> json) => DeployFailure(
    step: DeployFailureStep.values.namedOr(json['step'], .unknown),
    reason: json['reason'] as String,
  );

  Map<String, dynamic> toJson() => {'step': step.name, 'reason': reason};
}
