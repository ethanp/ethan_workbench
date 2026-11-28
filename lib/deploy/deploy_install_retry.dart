import 'package:ethan_utils/ethan_utils.dart';

import 'deploy_log_error_summary.dart';

/// An iPhone install attempt that failed and was tried again.
///
/// `deploy.rb` frames each attempt's output with an `── Install attempt N ──`
/// header and, when that attempt fails and another follows, a
/// `✗ Install attempt N failed (exit E); retrying` line. Reading those frames
/// out of the job log keeps the first attempt's error findable after the
/// retry succeeds, when nothing else would say it ever failed.
class const DeployInstallRetry({
  required final int failedAttempt,
  required final int exitStatus,

  /// Everything the failed attempt printed.
  required final String attemptOutput,
}) {
  static final _attemptHeader = RegExp(r'^── Install attempt (\d+) ──$');
  static final _attemptFailed = RegExp(
    r'^✗ Install attempt (\d+) failed \(exit (\d+)\)',
  );

  /// Retries recorded in [log], oldest first; empty when every install
  /// attempt worked the first time.
  static List<DeployInstallRetry> allIn(String log) {
    final retries = <DeployInstallRetry>[];
    final attemptLines = <String>[];
    var inAttempt = false;
    for (final line in log.split('\n')) {
      if (_attemptHeader.hasMatch(line)) {
        inAttempt = true;
        attemptLines.clear();
        continue;
      }
      final failure = _attemptFailed.firstMatch(line);
      if (failure != null && inAttempt) {
        retries.add(
          DeployInstallRetry(
            failedAttempt: int.parse(failure.group(1)!),
            exitStatus: int.parse(failure.group(2)!),
            attemptOutput: attemptLines.join('\n').trim(),
          ),
        );
        inAttempt = false;
        continue;
      }
      if (inAttempt) attemptLines.add(line);
    }
    return retries;
  }

  /// One line naming what went wrong, from the attempt's own output.
  String get reason {
    if (attemptOutput.isEmpty) return 'No output (exit $exitStatus)';
    return DeployLogErrorSummary.failureHint(attemptOutput) ??
        'Exit $exitStatus';
  }

  /// All of [retries]' attempt output, for the on-disk copy.
  static String asFileText(List<DeployInstallRetry> retries) => retries
      .mapL(
        (retry) =>
            '── Install attempt ${retry.failedAttempt} failed '
            '(exit ${retry.exitStatus}) ──\n${retry.attemptOutput}\n',
      )
      .join('\n');
}
