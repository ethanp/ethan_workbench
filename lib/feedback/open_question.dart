/// One choice offered for a [QuestionPrompt].
class const QuestionOption({
  required final String label,
  final String description = '',
}) {
  static final _recommendedMark = RegExp(
    r'\s*\(recommended\)\s*$',
    caseSensitive: false,
  );

  bool get isRecommended => _recommendedMark.hasMatch(label);

  /// [label] as shown; the answer sent is still [label].
  String get name => label.replaceFirst(_recommendedMark, '');

  factory fromJson(Map<String, dynamic> json) => QuestionOption(
    label: json['label'] as String,
    description: json['description'] as String? ?? '',
  );
}

/// A picture a session attached to its question.
class const QuestionPicture({
  /// Its place among the question's pictures, which names it to the service.
  required final int index,
  required final String label,

  /// Which prompt it belongs to.
  required final int promptIndex,

  /// The option it shows; null when it goes with the whole prompt.
  final String? option,
}) {
  factory fromJson(int index, Map<String, dynamic> json) => QuestionPicture(
    index: index,
    label: json['label'] as String? ?? '',
    promptIndex: json['prompt'] as int? ?? 0,
    option: json['option'] as String?,
  );
}

/// One thing a session asks. Without [options] the answer is free text.
class const QuestionPrompt({
  required final String question,

  /// What kind of thing is asked, in a word. The hook sets it for a plan or a
  /// permission prompt; for other questions the session does.
  final String header = '',

  /// Opens the asking session in the Claude app on the Mac; null when unknown.
  final Uri? sessionLink,
  final List<QuestionOption> options = const [],
  final bool multiSelect = false,
}) {
  /// [question] without the Markdown images that attach its pictures.
  String get textWithoutPictures =>
      question.replaceAll(RegExp(r'!\[[^\]]*\]\([^)]*\)'), '').trim();

  /// A sentence ends at `.`, `?` or `!` before a capital, digit or quote,
  /// and at a blank line. The common abbreviations and list numbers do not end
  /// one.
  static final _sentenceBreak = RegExp(
    r'(?<=[.?!]["\u0027\u201d)\]]?)(?<!\b(?:e\.g|i\.e|vs)\.)(?<!^\d\.)'
    r'\s+(?=[A-Z0-9"\u0027\u201c`(])|\n\s*\n',
    multiLine: true,
  );

  /// What is asked: the last sentence of [textWithoutPictures].
  String get askedSentence {
    final String text = textWithoutPictures;
    final Match? lastBreak = _sentenceBreak.allMatches(text).lastOrNull;
    return lastBreak == null ? text : text.substring(lastBreak.end);
  }

  /// What leads up to [askedSentence]; empty when the question is one sentence.
  String get background {
    final String text = textWithoutPictures;
    return text.substring(0, text.length - askedSentence.length).trim();
  }

  /// The plan or tool call that waits for permission, word for word; null for a
  /// question. Only the session itself can allow it: any answer turns it down.
  String? get requestToAllow {
    final int start = question.indexOf('\n\n');
    if (sessionPermissionHeaders.contains(header) && start > 0) {
      return question.substring(start + 2);
    }
    return null;
  }

  /// Whether it is the first review of design-first feedback: which design to
  /// build. The service names its reviews by these headers.
  bool get asksForDesign => header == 'Design';

  /// Whether it is the second one: may what was built ship.
  bool get asksToShip => header == 'Review';

  /// Whether it asks which session takes a new item. The service asks that one
  /// itself, with the same header.
  bool get asksWhereToRoute => header == 'Route';

  static const sessionPermissionHeaders = {'Permission', 'Plan'};

  factory fromJson(Map<String, dynamic> json) => QuestionPrompt(
    question: json['question'] as String,
    header: json['header'] as String? ?? '',
    sessionLink: switch (json['sessionLink']) {
      final String link when link.startsWith('claude://') => Uri.tryParse(link),
      _ => null,
    },
    options: [
      for (final option in json['options'] as List<dynamic>? ?? const [])
        QuestionOption.fromJson(option as Map<String, dynamic>),
    ],
    multiSelect: json['multiSelect'] as bool? ?? false,
  );
}

/// What a Claude Code session on the Mac is waiting to be told.
class const OpenQuestion({
  required final String sessionId,

  /// Which of the session's questions this is; an answer must name it.
  required final String id,
  required final String sessionTitle,
  required final DateTime askedAt,
  required final List<QuestionPrompt> prompts,

  /// How many of the session's steps wait for the answer, as far as its hook
  /// can tell.
  final int stepsHeldUp = 0,

  /// The reply that ended in the question; empty for a dialog question.
  final String context = '',
  final List<QuestionPicture> pictures = const [],

  /// When it is decided without the user, for a question that does not wait.
  final DateTime? defaultsAt,
}) {
  /// The one holding up the most work first, then the one waiting longest.
  static int byWorkHeldUp(OpenQuestion a, OpenQuestion b) {
    final int bySteps = b.stepsHeldUp.compareTo(a.stepsHeldUp);
    return bySteps != 0 ? bySteps : a.askedAt.compareTo(b.askedAt);
  }

  /// The start of the id of the feedback this session was opened for, which the
  /// watcher puts in the session's name; null for any other session.
  String? get feedbackIdStart =>
      RegExp(r'^Feedback ([0-9a-f]{8})$').firstMatch(sessionTitle)?.group(1);

  factory fromJson(Map<String, dynamic> json) => OpenQuestion(
    sessionId: json['sessionId'] as String,
    id: json['id'] as String,
    sessionTitle: json['title'] as String? ?? '',
    askedAt: DateTime.parse(json['askedAt'] as String),
    // The hook puts it on the first prompt, which the service passes on as is.
    stepsHeldUp: switch (json['questions']) {
      [{'stepsHeldUp': final int steps}, ...] => steps,
      _ => 0,
    },
    context: json['context'] as String? ?? '',
    defaultsAt: DateTime.tryParse(json['defaultsAt'] as String? ?? ''),
    pictures: [
      for (final (index, picture)
          in (json['pictures'] as List<dynamic>? ?? const []).indexed)
        QuestionPicture.fromJson(index, picture as Map<String, dynamic>),
    ],
    prompts: [
      for (final prompt in json['questions'] as List<dynamic>)
        QuestionPrompt.fromJson(prompt as Map<String, dynamic>),
    ],
  );
}
