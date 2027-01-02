import 'package:collection/collection.dart';

import '../random_id.dart';
import 'stored_json.dart';

/// What the user and Claude said about a piece of feedback after it was sent,
/// kept with it, oldest first:
///
///     { id, at, from: 'user' | 'claude' | 'agent', text, question?, kind?, isRead?,
///       pickedUpAt?, pictures? }
///
/// `question` is on an answer of the user's to what a session asked: a question,
/// or a permission or plan prompt. Answers to a review or a routing have none.
///
/// `from` is `claude` for the session on the item, and `agent` for another that
/// added a follow-up because the user asked it to. Those are not the user's
/// words: they approve nothing and answer nothing.
///
/// `kind` is `followUp` for what was added to the item since, which a session
/// has to be told of and which has `isRead` once one was; and `result` for what
/// an earlier session did, before a follow-up reopened the feedback. `pictures`
/// are `{ label, file, markedFile?, markup? }`, with files as
/// `FeedbackStore.picture` takes them.
///
/// `isRead` is false on what no session has been told of: a follow-up, or an
/// answer to a review, which the session that asked is no longer there to hear.
/// `pickedUpAt` is when one was. What was typed or answered in the session
/// itself has neither.
extension type const Conversation(List<Map<String, dynamic>> messages) {
  /// An answer given in Workbench is also reported by the session it reached.
  static const _sameAnswerWithin = Duration(minutes: 2);

  static final _pictureLink = RegExp(r'!\[[^\]]*\]\([^)\n]*\)');

  static String _withoutPictureLinks(String text) =>
      text.replaceAll(_pictureLink, '').trim();

  Conversation withMessage({
    required String from,
    required String text,
    String? id,
    String? at,
    String? question,
    String? kind,
    bool? isRead,
    List<Map<String, dynamic>>? pictures,
  }) {
    final List<Map<String, dynamic>> extended = [
      ...messages,
      {
        'id': id ?? randomId(),
        'at': at ?? DateTime.now().asServiceTime,
        'text': _withoutPictureLinks(text),
        'from': from,
        'question': ?question,
        'kind': ?kind,
        'isRead': ?isRead,
        'pictures': ?pictures,
      },
    ];
    // Stable, so that what is said at one moment keeps its order.
    mergeSort(
      extended,
      compare: (a, b) => a.text('at')!.compareTo(b.text('at')!),
    );
    return Conversation(extended);
  }

  /// Leaves out a question Claude's last message already asked, and an exchange
  /// told twice. [isAskedBySession] keeps the question on the answer, also on one
  /// already told without it.
  Conversation withExchange({
    required String question,
    required String answer,
    String? askedAt,
    List<Map<String, dynamic>>? pictures,
    String? at,
    bool? isRead,
    bool isAskedBySession = false,
  }) {
    final String answeredAt = at ?? DateTime.now().asServiceTime;
    final String asked = _withoutPictureLinks(question);
    final Map<String, dynamic>? kept = messages.indexed.firstWhereOrNull((
      entry,
    ) {
      final (int index, Map<String, dynamic> message) = entry;
      if (message['from'] != 'user' ||
          message['text'] != answer.trim() ||
          DateTime.parse(answeredAt)
                  .difference(DateTime.parse(message.text('at')!))
                  .abs() >=
              _sameAnswerWithin) {
        return false;
      }
      // Two questions can get the same answer, such as "Yes".
      final String? answeredQuestion = message.text('question');
      if (answeredQuestion != null) return answeredQuestion == asked;
      return messages
          .take(index)
          .any(
            (earlier) =>
                earlier['from'] == 'claude' &&
                earlier.text('text')!.contains(asked),
          );
    })?.$2;
    if (kept != null) {
      if (!isAskedBySession) return this;
      return Conversation([
        for (final message in messages)
          identical(message, kept) ? {...message, 'question': asked} : message,
      ]);
    }
    final Map<String, dynamic>? last = messages.lastWhereOrNull(
      (message) => message['from'] != 'agent',
    );
    final bool isAsked =
        last?['from'] == 'claude' && last!.text('text')!.endsWith(asked);
    return (isAsked
            ? this
            : withMessage(
                from: 'claude',
                text: question,
                at: askedAt ?? answeredAt,
                pictures: pictures,
              ))
        .withMessage(
          from: 'user',
          text: answer,
          at: answeredAt,
          question: isAskedBySession ? asked : null,
          isRead: isRead,
        );
  }

  /// The conversation as served: each message for a session with `pickedUpAt`,
  /// when one got it, or `isAwaitingPickUp`. With neither, it was read and
  /// nothing recorded when, as on feedback from before that was kept.
  /// [reviewAnswers] is when each review was answered, which tells an old answer
  /// to one from what was said straight to a session.
  List<Map<String, dynamic>> withPickUps(Set<String?> reviewAnswers) => [
    for (final message in messages) _withPickUp(message, reviewAnswers),
  ];

  static Map<String, dynamic> _withPickUp(
    Map<String, dynamic> message,
    Set<String?> reviewAnswers,
  ) {
    if (message['from'] == 'claude' || message['pickedUpAt'] != null) {
      return message;
    }
    final Object? isRead = message['isRead'];
    final bool isFollowUp = message['kind'] == 'followUp';
    if (isRead == false || (isFollowUp && isRead != true)) {
      return {...message, 'isAwaitingPickUp': true};
    }
    if (isFollowUp || isRead == true || reviewAnswers.contains(message['at'])) {
      return message;
    }
    return {...message, 'pickedUpAt': message['at']};
  }

  /// Whether the user wrote [quote] in a follow-up of the current round: since
  /// the last result, when it has been reopened. An agent's follow-up does not
  /// count, so this is what a session cannot make up to approve its own work.
  bool isQuotedInFollowUpOfThisRound(String quote) {
    if (quote.trim().isEmpty) return false;
    return messages
        .skip(
          messages.lastIndexWhere((message) => message['kind'] == 'result') + 1,
        )
        .any(
          (message) =>
              message['kind'] == 'followUp' &&
              message['from'] == 'user' &&
              message.text('text')!.contains(quote.trim()),
        );
  }
}
