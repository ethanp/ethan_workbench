/// The steps of feedback the user asked to see designed before it is built. The
/// service decides which one it is at.
enum DesignFirstStep({
  /// Whether it waits for the user rather than for a session.
  final bool isUsers = false,
}) {
  /// A session draws different designs.
  design(),

  /// The user picks one.
  pick(isUsers: true),
  build(),

  /// The user looks at what was built, and lets it ship or asks for changes.
  review(isUsers: true),
  ship(),
}
