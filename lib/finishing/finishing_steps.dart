import 'shipped_change.dart';

/// What finishing a shipped change does on this Mac and asks of the feedback
/// service. Each throws [FinishingFailure] when it cannot be done.
abstract interface class FinishingSteps {
  /// Puts what one copy of the code holds on the release train, and resolves
  /// once a train has taken it. [changes] are the items shipped from that copy.
  Future<TrainOutcome> land(List<ShippedChange> changes);

  /// Records that [change] landed and what is left to do for it.
  Future<void> noteLanded(ShippedChange change, TrainOutcome outcome);

  Future<void> deployServer();

  /// Applies one new migration, by its path under `Active/`.
  Future<void> migrate(String migrationPath);

  Future<void> waitForDeploys(List<String> jobIds);

  /// Waits for other sessions and any open workout, then installs on the phone.
  /// Resolves to false when a workout stayed open and nothing was installed.
  Future<bool> installWorkoutsOnPhone();

  Future<void> refreshRunningApps(List<String> landedFiles);

  /// Restarts the daemon, or has it restart once its queue is idle, when
  /// [landedFiles] change what it runs. Resolves to false when it goes on
  /// running the old code, and never throws: the change is on main either way.
  Future<bool> restartDaemonRunning(List<String> landedFiles);

  Future<void> resolve(ShippedChange change, {required String resolution});

  /// Gives the item back, so that another session takes it up.
  Future<void> sendBack(
    ShippedChange change, {
    required String reason,
    required String cause,
  });
}

class const FinishingFailure(
  final String message, {

  /// What failed, in a few words.
  final String cause = 'The factory could not finish it',
}) implements Exception;
