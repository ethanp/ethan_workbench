import 'dart:typed_data';

import 'package:collection/collection.dart';

import 'stored_json.dart';

/// What nobody but the hook that asks can bring an answer to: permission
/// prompts, plans, and the questions of sessions on no feedback. What a session
/// asks about its item is kept with the item instead: see [SessionQuestion]. Held
/// in memory only: a question exists while its hook keeps asking for the answer,
/// so whatever a restart loses is put back by the next ask.
class QuestionBoard({final DateTime Function() now = DateTime.now}) {
  /// The hook asks every few seconds; silence this long means nobody is
  /// listening.
  static const _listeningFor = Duration(seconds: 30);

  /// A session this long silent is gone, and its pictures can be let go.
  static const _forgottenAfter = Duration(days: 1);

  final Map<String, _HeldQuestion> _bySession = {};

  /// Posts or keeps up the session's question, replacing any earlier one. The
  /// reply holds its answers once there are some, else null, and which of its
  /// pictures are still to be sent.
  ///
  /// [asked] is `{ id, title?, context?, questions, pictures? }`, pictures being
  /// `[{ label, prompt, option? }]`; a picture is known by its position in the
  /// list.
  Map<String, dynamic> keep(String sessionId, Map<String, dynamic> asked) {
    final _HeldQuestion? held = _bySession[sessionId];
    final _HeldQuestion current = held != null && held.id == asked['id']
        ? held
        : _HeldQuestion(id: asked.text('id')!, askedAt: now().asServiceTime);
    current
      ..asked = asked
      ..seenAt = now();
    _bySession[sessionId] = current;
    return {
      'answers': current.answers,
      'missingPictures': [
        for (int index = 0; index < current.pictures.length; index++)
          if (current.bytesByIndex[index] == null) index,
      ],
    };
  }

  /// Whether this very question is already listed, or was answered.
  bool holds(String sessionId, String id) => _bySession[sessionId]?.id == id;

  /// False when the session has no such picture.
  bool keepPicture(String sessionId, int index, Uint8List bytes) {
    final _HeldQuestion? question = _bySession[sessionId];
    if (question == null || index >= question.pictures.length) return false;
    question.bytesByIndex[index] = bytes;
    return true;
  }

  Uint8List? picture(String sessionId, int index) =>
      _bySession[sessionId]?.bytesByIndex[index];

  /// Unanswered questions someone is still waiting on, oldest first.
  List<Map<String, dynamic>> open() {
    _bySession.removeWhere(
      (sessionId, question) =>
          now().difference(question.seenAt) > _forgottenAfter,
    );
    final List<Map<String, dynamic>> listed = [
      for (final MapEntry(key: sessionId, value: question)
          in _bySession.entries)
        if (question.answers == null &&
            now().difference(question.seenAt) < _listeningFor)
          {
            'sessionId': sessionId,
            'id': question.id,
            'askedAt': question.askedAt,
            'title': ?question.asked['title'],
            'context': ?question.asked['context'],
            'questions': question.asked['questions'],
            'pictures': question.pictures,
          },
    ];
    mergeSort(
      listed,
      compare: (a, b) => a.text('askedAt')!.compareTo(b.text('askedAt')!),
    );
    return listed;
  }

  /// When each session at an open permission prompt or plan asked, by its full
  /// id. A subagent's prompt holds up only that subagent.
  Map<String, String> get promptedAt => {
    for (final question in open())
      if (_bySession[question['sessionId']]!.asked
          case {
                'claudeSession': final String claudeSession,
                'questions': [{'header': 'Permission' || 'Plan'}, ...],
              } &&
              final asked
          when asked['isOfSubagent'] != true)
        claudeSession: question.text('askedAt')!,
  };

  /// False when that question is no longer open.
  bool answer(String sessionId, Object? id, Map<String, dynamic> answers) {
    if (!open().any(
      (question) => question['sessionId'] == sessionId && question['id'] == id,
    )) {
      return false;
    }
    _bySession[sessionId]!.answers = answers;
    return true;
  }

  void withdraw(String sessionId) => _bySession.remove(sessionId);
}

class _HeldQuestion({required final String id, required final String askedAt}) {
  Map<String, dynamic> asked = const {};
  late DateTime seenAt;
  Map<String, dynamic>? answers;
  final Map<int, Uint8List> bytesByIndex = {};

  List<dynamic> get pictures => asked['pictures'] as List? ?? const [];
}
