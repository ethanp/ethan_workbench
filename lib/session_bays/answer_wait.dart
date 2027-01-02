/// What a piece of feedback waits for around an answer of the user's. Its
/// session holds no bay meanwhile.
enum AnswerWait({
  /// What a chip says of it.
  required final String chipLabel,

  /// What it waits for, as a line of its own.
  required final String caption,
}) {
  /// Its session asked the user something, which is still open.
  user(chipLabel: 'Your answer', caption: 'Waits for your answer'),

  /// The user has answered, and it goes on once it has a bay.
  bay(
    chipLabel: 'Answered',
    caption: 'You answered. It goes on once a bay is free',
  ),
}
