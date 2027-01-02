import 'shipped_change.dart';

/// What finishing a shipped change does on this Mac and asks of the feedback
/// service. Each throws [FinishingFailure] when the change cannot be finished,
/// [FinishingInterrupted] when the factory could not get on with it for a
/// reason of its own, and [SupersededShipment] when the service no longer has
/// the ship it was asked about.
abstract interface class FinishingSteps {
  /// Puts what one copy of the code holds on the release train, and resolves
  /// once a train has taken it. [changes] are the items shipped from that copy.
  Future<TrainOutcome> land(List<ShippedChange> changes);

  /// Records that [change] landed and what is left to do for it.
  Future<void> noteLanded(ShippedChange change, TrainOutcome outcome);

  /// Why the factory starts no deploy now, or null.
  Future<String?> reasonNotToDeploy();

  /// Puts [deploy] in the deploy queue for what [changes] landed, and resolves
  /// to its job's id, if told.
  Future<String?> queueDeploy(
    UnqueuedDeploy deploy, {
    required List<ShippedChange> changes,
  });

  Future<void> deployServer();

  /// Ships what the home server's daily bank pull is built from.
  Future<void> deployBankPull();

  /// Applies one new migration, by its path under `Active/`, unless it already
  /// ran for [change]'s copy since it landed.
  Future<void> migrate(ShippedChange change, String migrationPath);

  /// Records that nothing is left to do for what [change]'s copy landed.
  Future<void> noteLandingFinished(ShippedChange change);

  Future<void> waitForDeploys(List<String> jobIds);

  /// Waits for other sessions and any open workout, then installs on the phone
  /// what [changes] landed. Resolves to false when a workout stayed open and
  /// nothing was installed.
  Future<bool> installWorkoutsOnPhone(List<ShippedChange> changes);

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

  /// Records on [change] that this pass failed, so that one that keeps failing
  /// is shown to the user.
  Future<void> noteStall(ShippedChange change, {required String reason});
}

/// Something is wrong with the change: it goes back to a session.
class const FinishingFailure(
  final String message, {

  /// What failed, in a few words.
  final String cause = 'The factory could not finish it',
}) implements Exception {
  @override
  String toString() => message;
}

/// The factory's own plumbing failed, such as the daemon or the feedback
/// service not answering: the change stays shipped for the next pass.
class const FinishingInterrupted(final String message) implements Exception {
  @override
  String toString() => message;
}

/// A newer ship replaced this one, or it is no longer the factory's.
class const SupersededShipment(final String message) implements Exception {
  @override
  String toString() => message;
}
