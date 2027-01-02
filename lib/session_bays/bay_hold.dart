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

  /// One for a running release train, and one while [deployingProjectName] (the
  /// deploy queue's) names a deploy. A deploy held for another session's changes
  /// must not be named: it may wait for the very session a bay would take.
  static List<BayHold> whileShipping({
    required bool isTrainRunning,
    required String? deployingProjectName,
  }) => [
    if (isTrainRunning)
      const BayHold(BayHoldCause.releaseTrain, 'the release train'),
    if (deployingProjectName != null)
      BayHold(BayHoldCause.deployQueue, 'the $deployingProjectName deploy'),
  ];
}
