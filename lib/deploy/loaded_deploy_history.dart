import 'package:ethan_utils/ethan_utils.dart';

import 'deploy_batch.dart';
import 'deploy_run_record.dart';

/// The part of the ledger the Deploys screen has loaded: always the newest runs,
/// then as many older pages as were asked for, with no run missing in between.
class const LoadedDeployHistory._({
  /// Newest first.
  required final List<DeployRunRecord> runs,

  /// The ledger's first run, once a page has shown where the ledger starts.
  final String? _firstRunId,
}) {
  static const LoadedDeployHistory none = LoadedDeployHistory._(runs: []);

  /// Whether nothing older is left to load.
  bool get reachesFirstDeploy =>
      runs.length < DeployRunRecord.historyPageSize ||
      runs.last.runId == _firstRunId;

  /// Newest first. While older runs are left to load, the oldest loaded batch
  /// may be missing its first ones, which would give it the wrong verdict, so
  /// it is held back unless it is the only one.
  List<DeployBatch> get batches {
    final List<DeployBatch> loadedBatches = DeployBatch.newestFirst(runs);
    if (reachesFirstDeploy || loadedBatches.length < 2) return loadedBatches;
    return loadedBatches.sublist(0, loadedBatches.length - 1);
  }

  /// With a fresh page of the newest runs. Older pages stay, unless so much was
  /// deployed since that there would be a hole between them and [newestRuns].
  LoadedDeployHistory withNewest(List<DeployRunRecord> newestRuns) {
    final bool olderPagesLoaded = runs.length > DeployRunRecord.historyPageSize;
    final bool overlaps = runs.any(
      (run) => run.runId == newestRuns.lastOrNull?.runId,
    );
    return LoadedDeployHistory._(
      runs: [
        ...newestRuns,
        if (olderPagesLoaded && overlaps)
          ...runs.where(
            (run) => run.startedAt.isBefore(newestRuns.last.startedAt),
          ),
      ],
      firstRunId: _firstRunId,
    );
  }

  /// With the page of runs that started before [startedBefore]. Unchanged when
  /// the history was refreshed meanwhile and no longer ends there.
  LoadedDeployHistory withOlder(
    List<DeployRunRecord> page, {
    required DateTime startedBefore,
  }) {
    if (runs.lastOrNull?.startedAt != startedBefore) return this;
    // A daemon from before paging answers with its newest runs again.
    final List<DeployRunRecord> olderRuns = page.whereL(
      (run) => run.startedAt.isBefore(startedBefore),
    );
    final List<DeployRunRecord> allRuns = [...runs, ...olderRuns];
    return LoadedDeployHistory._(
      runs: allRuns,
      firstRunId: olderRuns.length < DeployRunRecord.historyPageSize
          ? allRuns.last.runId
          : _firstRunId,
    );
  }
}
