/// A picture shown with a [FeedbackMessage].
class const FeedbackMessagePicture({
  required final String label,

  /// What the service calls it: the copy with the user's marks when they made
  /// any.
  required final String file,

  /// The note on each numbered mark, in order; empty for a mark without one.
  final List<String> markNotes = const [],
}) {
  factory fromJson(Map<String, dynamic> json) => FeedbackMessagePicture(
    label: json['label'] as String,
    file: json['markedFile'] as String? ?? json['file'] as String,
    markNotes: [
      if (json['markup'] case {'marks': final List<dynamic> marks})
        for (final mark in marks)
          (mark as Map<String, dynamic>)['note'] as String? ?? '',
    ],
  );
}

/// Something the user or Claude said about feedback after it was sent: a
/// question or its answer, words typed into the session, a follow-up, or the
/// result a follow-up reopened.
class const FeedbackMessage({
  required final String id,
  required final bool isFromUser,
  required final String text,
  required final DateTime at,
  final List<FeedbackMessagePicture> pictures = const [],

  /// A follow-up that no session has read yet.
  final bool isUnread = false,

  /// When a session got it: at once for what was said straight to one. Null
  /// while [isAwaitingPickUp], for Claude's, and when nothing recorded it.
  final DateTime? pickedUpAt,

  /// Whether no session has it yet: a follow-up, or an answer to a review.
  final bool isAwaitingPickUp = false,
}) {
  /// Whether it had to wait for a session to get it.
  bool get wasPickedUpLater => pickedUpAt != null && pickedUpAt != at;

  factory fromJson(Map<String, dynamic> json) => FeedbackMessage(
    id: json['id'] as String,
    isFromUser: json['from'] == 'user',
    text: json['text'] as String,
    at: DateTime.parse(json['at'] as String),
    pictures: [
      for (final picture in json['pictures'] as List<dynamic>? ?? const [])
        FeedbackMessagePicture.fromJson(picture as Map<String, dynamic>),
    ],
    isUnread: json['kind'] == 'followUp' && json['isRead'] != true,
    pickedUpAt: DateTime.tryParse(json['pickedUpAt'] as String? ?? ''),
    isAwaitingPickUp: json['isAwaitingPickUp'] as bool? ?? false,
  );
}
