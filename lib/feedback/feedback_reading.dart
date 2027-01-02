import 'dart:convert';
import 'dart:typed_data';

import 'package:ethan_sync/ethan_sync.dart';

import '../version_skew/home_server_answers.dart';
import '../version_skew/known_names.dart';
import '../version_skew/version_skew_watch.dart';
import 'feedback_changes.dart';
import 'open_question.dart';
import 'received_feedback.dart';
import 'session_progress.dart';

/// What the feedback service gives Workbench: everything the apps sent, and what
/// Claude Code sessions ask. Each call throws [FeedbackServiceUnreachable],
/// [FeedbackRefused] or [UnreadableAnswer].
extension FeedbackReading on FeedbackService {
  /// Everything ever received, resolved included, oldest first.
  Future<List<ReceivedFeedback>> fetchReceived() =>
      _fetchList('/feedback?status=all', 'feedback', ReceivedFeedback.fromJson);

  /// One as it stands now.
  Future<ReceivedFeedback> fetchOne(String feedbackId) =>
      requestJson('GET', '/feedback/$feedbackId', ReceivedFeedback.fromJson);

  /// Replaces what it says, and returns it as it then stands. Refused once a
  /// session may have read it.
  Future<ReceivedFeedback> editMessage(String feedbackId, String message) =>
      requestJson(
        'PUT',
        '/feedback/$feedbackId/message',
        ReceivedFeedback.fromJson,
        body: jsonEncode({'message': message, 'editedBy': 'user'}),
      );

  /// The sessions its work record holds, oldest first.
  Future<List<PastSession>> fetchWorkRecord(String feedbackId) => _fetchList(
    '/feedback/$feedbackId/work',
    'sessions',
    PastSession.fromJson,
  );

  /// The diff of its code: what it put on main, and until it is resolved what
  /// its session has yet to land.
  Future<FeedbackChanges> fetchChanges(String feedbackId) => requestJson(
    'GET',
    '/feedback/$feedbackId/changes',
    FeedbackChanges.fromJson,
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
  Future<List<OpenQuestion>> fetchOpenQuestions() async =>
      (await _fetchList('/questions', 'questions', OpenQuestion.fromJson))
        ..sort(OpenQuestion.byWorkHeldUp);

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

  Future<List<T>> _fetchList<T>(
    String path,
    String key,
    T Function(Map<String, dynamic> json) read,
  ) => requestJson(
    'GET',
    path,
    (json) => (json[key] as List<dynamic>).readEach(read),
  );

  Future<Uint8List> _fetchPng(String path) async =>
      (await request('GET', path)).bodyBytes;
}
