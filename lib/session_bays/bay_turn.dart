/// Who gets the next open bay, first to last. Within a turn the oldest goes
/// first: the oldest answer among [answered], else the item sent first.
enum BayTurn() {
  urgent,

  /// The user has answered its question or review.
  answered,

  /// Its session was stopped to make room for an urgent item.
  bumped,
  newWork,

  /// An update of a campaign's list.
  campaignUpdate,
}
