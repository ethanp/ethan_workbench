import 'deploy_job.dart';
import 'deploy_run_record.dart';

/// One app's past deploys to one platform, and which source each put there.
class const EarlierDeploys({
  /// Newest first.
  required final List<DeployRunRecord> runs,
}) {
  /// When the source of the installed version was read; null when no deploy is
  /// known to have installed one.
  DateTime? get installedSourceReadAt {
    for (final (index, run) in runs.indexed) {
      if (run.status != DeployJobStatus.succeeded) continue;
      if (!_onlyInstalled(run)) return run.startedAt;
      // It installed what an earlier run had built.
      return EarlierDeploys(runs: runs.sublist(index + 1)).lastBuild?.startedAt;
    }
    return null;
  }

  /// The run whose build is on disk, which **Install again** installs.
  DeployRunRecord? get lastBuild => runs
      .where((run) => run.stageDurations.containsKey(_buildingStage))
      .firstOrNull;

  static const _buildingStage = 'building';

  /// Runs recorded before stage times were kept have none, and count as whole
  /// deploys.
  static bool _onlyInstalled(DeployRunRecord run) =>
      run.stageDurations.isNotEmpty &&
      !run.stageDurations.containsKey(_buildingStage) &&
      run.outcome != DeployOutcome.unchanged;
}
