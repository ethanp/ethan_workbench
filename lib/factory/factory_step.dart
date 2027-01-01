/// The four parts of a change's way through the factory.
enum ChangePhase() {
  design,
  implement,
  test,
  ship;

  String get title => '${name[0].toUpperCase()}${name.substring(1)}';
}

/// Where a change is on the Factory tab's station line, in the order it travels
/// it. Waiting for a session is not on the line.
enum FactoryStep(final ChangePhase phase, {required final String title}) {
  design(ChangePhase.design, title: 'Design'),
  implement(ChangePhase.implement, title: 'Implement'),

  /// Its session's test run holds no test slot yet.
  waitToTest(ChangePhase.test, title: 'Wait to test'),
  test(ChangePhase.test, title: 'Test'),

  /// Shipped, and no release train has taken it.
  waitForTrain(ChangePhase.ship, title: 'Wait for train'),

  /// The running train is stacking it on main.
  boardTrain(ChangePhase.ship, title: 'Board train'),

  /// The running train is checking it.
  rideTrain(ChangePhase.ship, title: 'Ride train'),

  /// Every check passed and the train is moving main.
  landOnMain(ChangePhase.ship, title: 'Land on main'),

  /// On main, with deploys of its app queued, running or not yet queued.
  deployAndInstall(ChangePhase.ship, title: 'Deploy + install'),

  /// Installed: the factory refreshes running apps and resolves it.
  resolve(ChangePhase.ship, title: 'Resolve'),
}
