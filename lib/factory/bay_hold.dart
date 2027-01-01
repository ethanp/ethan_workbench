import 'package:collection/collection.dart';

import '../deploy/deploy_job.dart';
import '../deploy/deploy_queue.dart';

/// What the factory ships that takes up a bay.
enum BayHoldCause { releaseTrain, deployQueue }

/// A bay kept from new work while the factory ships, so that the Mac does not
/// carry a full set of sessions on top of a release train and deploys. It stops
/// no session: with every bay taken, the next one to free up stays closed.
/// Urgent items take it all the same.
class const BayHold(
  final BayHoldCause cause,

  /// Such as `the release train`.
  final String heldFor,
) {
  String get caption => 'held for $heldFor';

  /// One for a running release train, and one until the deploy queue has no
  /// deploy running or queued. A deploy held for another session's changes keeps
  /// none: it may wait for hours, and for the very session a bay would take.
  static List<BayHold> whileShipping({
    required bool isTrainRunning,
    required DeployQueue deployQueue,
  }) {
    final DeployJob? deploy = [
      ...?deployQueue.active,
      ...deployQueue.waiting,
    ].firstWhereOrNull((job) => !job.isHeld);
    return [
      if (isTrainRunning)
        const BayHold(BayHoldCause.releaseTrain, 'the release train'),
      if (deploy != null)
        BayHold(BayHoldCause.deployQueue, 'the ${deploy.projectName} deploy'),
    ];
  }
}
