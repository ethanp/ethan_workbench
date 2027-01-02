import 'picture_mark.dart';
import '../version_skew/known_names.dart';

/// A picture shown with a [FeedbackMessage].
class const FeedbackMessagePicture({
  required final String label,

  /// What the service calls it: the copy with the user's marks when they made
  /// any.
  required final String file,

  /// The user's marks, in their numbered order.
  final List<PictureMark> marks = const [],
}) {
  factory fromJson(Map<String, dynamic> json) => FeedbackMessagePicture(
    label: json['label'] as String,
    file: json['markedFile'] as String? ?? json['file'] as String,
    marks: PictureMark.listFromMarkup(json['markup']),
  );
}

/// Who wrote a [FeedbackMessage] or changed what feedback says.
enum FeedbackAuthor(final String label) {
  user('You'),

  /// The session on the feedback.
  claude('Claude'),

  /// Another session, which the user asked to.
  agent('An agent'),

  /// What another version wrote and this one does not know.
  unknown('Unknown'),
}

/// What feedback said before an edit.
class const EarlierMessage({
  required final String text,
  required final DateTime replacedAt,
  required final FeedbackAuthor replacedBy,
}) {
  factory fromJson(Map<String, dynamic> json) => EarlierMessage(
    text: json['message'] as String,
    replacedAt: DateTime.parse(json['replacedAt'] as String),
    replacedBy: FeedbackAuthor.values.namedOr(json['replacedBy'], .unknown),
  );
}

/// Something said about feedback after it was sent: a question or its answer,
/// words typed into the session, a follow-up, or the result a follow-up
/// reopened.
class const FeedbackMessage({
  required final String id,
  required final FeedbackAuthor author,
  required final String text,
  required final DateTime at,
  final List<FeedbackMessagePicture> pictures = const [],

  /// What the user, or an agent they asked to, added to the feedback since.
  final bool isFollowUp = false,

  /// The user's answer to a question, plan or permission prompt of a session.
  final bool isAnswer = false,

  /// A follow-up that no session has read yet.
  final bool isUnread = false,

  /// When a session got it: at once for what was said straight to one. Null
  /// while [isAwaitingPickUp], for Claude's, and when nothing recorded it.
  final DateTime? pickedUpAt,

  /// Whether no session has it yet: a follow-up, or an answer to a review.
  final bool isAwaitingPickUp = false,
}) {
  bool get isFromUser => author == FeedbackAuthor.user;

  /// Whether it had to wait for a session to get it.
  bool get wasPickedUpLater => pickedUpAt != null && pickedUpAt != at;

  factory fromJson(Map<String, dynamic> json) => FeedbackMessage(
    id: json['id'] as String,
    author: FeedbackAuthor.values.namedOr(json['from'], .unknown),
    text: json['text'] as String,
    at: DateTime.parse(json['at'] as String),
    pictures: [
      for (final picture in json['pictures'] as List<dynamic>? ?? const [])
        FeedbackMessagePicture.fromJson(picture as Map<String, dynamic>),
    ],
    isFollowUp: json['kind'] == 'followUp',
    isAnswer: json['from'] == 'user' && json['question'] is String,
    isUnread: json['kind'] == 'followUp' && json['isRead'] != true,
    pickedUpAt: DateTime.tryParse(json['pickedUpAt'] as String? ?? ''),
    isAwaitingPickUp: json['isAwaitingPickUp'] as bool? ?? false,
  );
}
