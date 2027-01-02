import 'dart:convert';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:http/http.dart' as http;

import 'version_skew_watch.dart';

/// The one way to read what the feedback service on the home server answers.
extension HomeServerAnswers on FeedbackService {
  /// Throws as [FeedbackService.request] does, and [UnreadableAnswer] for an
  /// answer that [read] cannot make sense of.
  Future<T> requestJson<T>(
    String method,
    String path,
    T Function(Map<String, dynamic> json) read, {
    String? body,
  }) async {
    final http.Response response = await request(method, path, body: body);
    final VersionSkewWatch watch = VersionSkewWatch.ofThisApp
      ..heardHeaders(AnswerWriter.homeServer, response.headers);
    return watch.read(
      AnswerWriter.homeServer,
      () => read(
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
      ),
    );
  }
}
