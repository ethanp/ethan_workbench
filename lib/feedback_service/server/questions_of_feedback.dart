import 'package:collection/collection.dart';

import 'feedback_standing.dart';
import 'session_question.dart';
import 'stored_feedback.dart';
import 'stored_json.dart';

/// The questions kept with a piece of feedback, each in the shape `GET
/// /questions` lists: what its session asks, and what the service itself puts to
/// the user, filed under the feedback's own id, which no session shares. All are
/// titled with the name its sessions have, by which Workbench finds the feedback.
extension FeedbackQuestions on StoredFeedback {
  static const _ownSessionLabel = 'Its own session';

  /// Enough to tell one item from another on a button.
  static const _maxHeadlineLength = 90;

  String get _title => 'Feedback ${id.substring(0, 8)}';

  /// What the item is about, in the line that stands for it.
  String get _headline {
    final String line =
        summary ??
        message
            .split('\n')
            .firstWhereOrNull((text) => text.trim().isNotEmpty)
            ?.trim() ??
        json
            .object('screenshotMarkup')
            ?.objects('marks')
            .map((mark) => mark.text('note'))
            .firstWhereOrNull((note) => note != null && note.isNotEmpty) ??
        'a screenshot';
    return line.length > _maxHeadlineLength
        ? '${line.substring(0, _maxHeadlineLength - 3).trimRight()}...'
        : line;
  }

  /// The choice of which session takes a new item, between its own and those of
  /// [candidates], `{ claudeSession, note }`, each named by the item of [all]
  /// (oldest first) that its session was started for.
  static List<Map<String, dynamic>> routeOptions(
    List<Map<String, dynamic>> candidates,
    List<StoredFeedback> all,
  ) {
    final Set<String> labels = {};
    final List<Map<String, dynamic>> options = [
      {
        'label': _ownSessionLabel,
        'description': 'Starts clean. Costs one more session.',
      },
    ];
    for (final candidate in candidates) {
      final Object? claudeSession = candidate['claudeSession'];
      final List<StoredFeedback> items = [
        for (final feedback in all)
          if (feedback.openSession?.claudeSession == claudeSession) feedback,
      ];
      final StoredFeedback? first =
          items.firstWhereOrNull(
            (feedback) => !feedback.openSession!.hasJoined,
          ) ??
          items.firstOrNull;
      if (first == null) continue;
      String label = 'With: ${first._headline}';
      // An answer names its option by label, so no two may share one.
      for (int count = 2; labels.contains(label); count += 1) {
        label = 'With: ${first._headline} ($count)';
      }
      labels.add(label);
      options.add({
        'label': label,
        'description': candidate['note'],
        'claudeSession': claudeSession,
      });
    }
    return options;
  }

  /// What its session asks, or null when nothing is left to answer.
  Map<String, dynamic>? get openSessionQuestion {
    final SessionQuestion? asked = unsettledQuestion;
    if (asked == null || !asked.isOpen) return null;
    return {
      'sessionId': asked.filedUnder,
      'id': asked.id,
      'title': _title,
      'askedAt': asked.askedAt,
      'context': ?asked.json['context'],
      'questions': asked.json['questions'],
      'pictures': [
        for (final picture in asked.pictures) {...picture}..remove('file'),
      ],
    };
  }

  /// The open routing question, which [FeedbackStanding.openRouting] says it has.
  Map<String, dynamic> get routingQuestion {
    final Map<String, dynamic> routing = currentRound.routing!;
    return {
      'sessionId': id,
      'id': routing['id'],
      'title': _title,
      'askedAt': routing['askedAt'],
      'defaultsAt': DateTime.parse(routing.text('askedAt')!)
          .add(FeedbackStanding.answersRoutingWithin)
          .asServiceTime,
      'context': routing['reason'],
      'questions': [
        {
          'question': 'Which session should fix "$_headline"?',
          'header': 'Route',
          'multiSelect': false,
          'options': [
            for (final option in routing.objects('options'))
              {'label': option['label'], 'description': ?option['description']},
          ],
        },
      ],
      'pictures': const [],
    };
  }

  /// The open review, which [FeedbackStanding.openReview] says it has.
  Map<String, dynamic> get reviewQuestion {
    final Map<String, dynamic> review = openReview!;
    final bool isOfBuild = buildReview != null;
    return {
      'sessionId': id,
      'id': review['id'],
      'title': _title,
      'askedAt': review['askedAt'],
      'context': ?review['context'],
      'questions': [
        {
          'question': review['question'],
          'header': isOfBuild ? 'Review' : 'Design',
          'multiSelect': false,
          'options': review['options'],
          'stepsHeldUp': isOfBuild ? 1 : 3,
        },
      ],
      'pictures': [
        for (final picture in review.objects('pictures'))
          {
            'label': picture['label'],
            'prompt': 0,
            'option': ?picture['option'],
          },
      ],
    };
  }
}
