/// A session that holds a bay, and the feedback it holds it for.
class const BayHolder({
  /// Its short id in `claude agents`.
  required final String claudeSession,
  required final List<String> itemIds,

  /// Since it was given the bay: a session that waited for the user's answer got
  /// another one afterwards. Null when that is not known.
  final DateTime? since,
});
