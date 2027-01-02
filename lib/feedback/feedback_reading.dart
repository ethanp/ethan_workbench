import 'dart:convert';
import 'dart:typed_data';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:http/http.dart' as http;

import 'feedback_changes.dart';
import 'open_question.dart';
import 'received_feedback.dart';
import 'session_progress.dart';

/// What the feedback service gives Workbench: everything the apps sent, and what
/// Claude Code sessions ask. Each call throws [FeedbackServiceUnreachable] or
/// [FeedbackRefused].
extension FeedbackReading on FeedbackService {
  /// Everything ever received, resolved included, oldest first.
  Future<List<ReceivedFeedback>> fetchReceived() async => [
    for (final feedback in await _fetchList('/feedback?status=all', 'feedback'))
      ReceivedFeedback.fromJson(feedback as Map<String, dynamic>),
  ];

  /// One as it stands now.
  Future<ReceivedFeedback> fetchOne(String feedbackId) async =>
      _feedbackIn(await request('GET', '/feedback/$feedbackId'));

  /// Replaces what it says, and returns it as it then stands. Refused once a
  /// session may have read it.
  Future<ReceivedFeedback> editMessage(
    String feedbackId,
    String message,
  ) async => _feedbackIn(
    await request(
      'PUT',
      '/feedback/$feedbackId/message',
      body: jsonEncode({'message': message, 'editedBy': 'user'}),
    ),
  );

  ReceivedFeedback _feedbackIn(http.Response response) =>
      ReceivedFeedback.fromJson(
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
      );

  /// The sessions its work record holds, oldest first.
  Future<List<PastSession>> fetchWorkRecord(String feedbackId) async => [
    for (final session in await _fetchList(
      '/feedback/$feedbackId/work',
      'sessions',
    ))
      PastSession.fromJson(session as Map<String, dynamic>),
  ];

  /// The diff of its code: what it put on main, and until it is resolved what
  /// its session has yet to land.
  Future<FeedbackChanges> fetchChanges(String feedbackId) async =>
      FeedbackChanges.fromJson(
        jsonDecode(
          utf8.decode(
            (await request('GET', '/feedback/$feedbackId/changes')).bodyBytes,
          ),
        ) as Map<String, dynamic>,
      );

  /// The PNG sent with it.
  Future<Uint8List> fetchScreenshot(String feedbackId) =>
      _fetchPng('/feedback/$feedbackId/screenshot');

  /// The copy with the user's marks drawn on it.
  Future<Uint8List> fetchMarkedScreenshot(String feedbackId) =>
      _fetchPng('/feedback/$feedbackId/marked-screenshot');

  /// The fix's `before` picture.
  Future<Uint8List> fetchBeforeScreenshot(String feedbackId) =>
      _fetchPng('/feedback/$feedbackId/before-screenshot');

  /// The fix's `after` picture.
  Future<Uint8List> fetchAfterScreenshot(String feedbackId) =>
      _fetchPng('/feedback/$feedbackId/after-screenshot');

  /// A picture kept with a review or a message of it, by the name the service
  /// gave the [file].
  Future<Uint8List> fetchKeptPicture(String feedbackId, String file) =>
      _fetchPng('/feedback/$feedbackId/pictures/$file');

  /// Asks for the session on it to be stopped. Refused when none can be.
  Future<void> stopSession(String feedbackId) =>
      request('POST', '/feedback/$feedbackId/stop');

  Future<void> setUrgent(String feedbackId, {required bool isUrgent}) =>
      request(
        'POST',
        '/feedback/$feedbackId/urgent',
        body: jsonEncode({'urgent': isUrgent}),
      );

  /// Takes [feedbackId] out of the work it was joined to, so that it gets a
  /// session of its own, and tells the session at work on the other.
  Future<void> splitFeedback(String feedbackId) => request(
    'POST',
    '/feedback/$feedbackId/split',
    body: jsonEncode({'byUser': true}),
  );

  /// Has [feedbackId] wait until [onId] is resolved too. Refused while a session is
  /// at work on it, or when it would wait on itself.
  Future<void> blockFeedback(
    String feedbackId, {
    required String onId,
    required String reason,
  }) => request(
    'POST',
    '/feedback/$feedbackId/block',
    body: jsonEncode({'onId': onId, 'reason': reason, 'byUser': true}),
  );

  /// Has [feedbackId] stop waiting for [onId], or for every item it is blocked
  /// on when that is null.
  Future<void> unblockFeedback(String feedbackId, {String? onId}) => request(
    'POST',
    '/feedback/$feedbackId/unblock',
    body: onId == null ? null : jsonEncode({'onId': onId}),
  );

  /// Asks for what the session on it runs to be cut off, so that it reads the
  /// unread follow-up now. Refused when that cannot be done.
  Future<void> interruptSession(String feedbackId) =>
      request('POST', '/feedback/$feedbackId/interrupt');

  /// Unsends a follow-up no session has read, with what sending it did.
  /// Refused once one has.
  Future<void> unsendFollowUp(String feedbackId, String messageId) =>
      request('DELETE', '/feedback/$feedbackId/follow-ups/$messageId');

  Future<Uint8List> fetchQuestionPicture(
    OpenQuestion question,
    QuestionPicture picture,
  ) => _fetchPng('/questions/${question.sessionId}/pictures/${picture.index}');

  /// What Claude Code sessions are waiting to be told, in the order of
  /// [OpenQuestion.byWorkHeldUp].
  Future<List<OpenQuestion>> fetchOpenQuestions() async => [
    for (final question in await _fetchList('/questions', 'questions'))
      OpenQuestion.fromJson(question as Map<String, dynamic>),
  ]..sort(OpenQuestion.byWorkHeldUp);

  /// [answers] maps each prompt's question to what was chosen or typed. Refused
  /// when the session no longer waits for it.
  Future<void> answerQuestion(
    OpenQuestion question,
    Map<String, String> answers,
  ) => request(
    'POST',
    '/questions/${question.sessionId}/answer',
    body: jsonEncode({'id': question.id, 'answers': answers}),
  );

  Future<List<dynamic>> _fetchList(String path, String key) async {
    final json = jsonDecode(
      utf8.decode((await request('GET', path)).bodyBytes),
    );
    return (json as Map<String, dynamic>)[key] as List<dynamic>;
  }

  Future<Uint8List> _fetchPng(String path) async =>
      (await request('GET', path)).bodyBytes;
}
