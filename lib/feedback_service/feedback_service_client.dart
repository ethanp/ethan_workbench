import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// The feedback service, as a program on this Mac calls it: at the first of its
/// addresses that answers, which changes as the Mac changes networks.
/// What the service answered, or that it did not.
class const FeedbackServiceFailure(
  final String message, {

  /// What it answered with, or null when it did not answer.
  final int? statusCode,
}) implements Exception {
  @override
  String toString() => message;
}

class FeedbackServiceClient({
  /// Most preferred first.
  required final List<String> urls,
  required final String password,
  required final http.Client httpClient,
}) {
  /// From `FEEDBACK_URLS` and `FEEDBACK_PASSWORD`, as `feedback-env.sh` sets
  /// them.
  factory fromEnvironment(
    Map<String, String> environment,
    http.Client httpClient,
  ) {
    final String? urls = environment['FEEDBACK_URLS']?.trim();
    final String? password = environment['FEEDBACK_PASSWORD']?.trim();
    if (urls == null || urls.isEmpty || password == null || password.isEmpty) {
      throw const FeedbackServiceFailure(
        'Set FEEDBACK_URLS and FEEDBACK_PASSWORD, as feedback-env.sh does.',
      );
    }
    return FeedbackServiceClient(
      urls: urls.split(RegExp(r'\s+')),
      password: password,
      httpClient: httpClient,
    );
  }

  static const _routeTimeout = Duration(seconds: 2);
  static const _requestTimeout = Duration(seconds: 30);

  /// Throws with what went wrong at each address when none answers.
  Future<String> _reachableUrl() async {
    final failures = <String>[];
    for (final url in urls) {
      try {
        final response = await httpClient
            .get(Uri.parse('$url/health'))
            .timeout(_routeTimeout);
        if (response.statusCode == 200) return url;
        failures.add('$url answered ${response.statusCode}');
      } on TimeoutException {
        failures.add('$url gave no answer in ${_routeTimeout.inSeconds} s');
      } on Exception catch (error) {
        failures.add('$url failed: $error');
      }
    }
    throw FeedbackServiceFailure(
      'The feedback service did not answer at any of its addresses.\n'
      '${failures.join('\n')}',
    );
  }

  Future<Map<String, dynamic>> get(String path) => _json('GET', path);

  Future<Map<String, dynamic>> post(
    String path, [
    Map<String, Object?>? body,
  ]) => _json('POST', path, body);

  Future<Map<String, dynamic>> put(String path, Map<String, Object?> body) =>
      _json('PUT', path, body);

  Future<Map<String, dynamic>> delete(String path) => _json('DELETE', path);

  Future<Map<String, dynamic>> _json(
    String method,
    String path, [
    Map<String, Object?>? body,
  ]) async {
    final http.Response response = await send(method, path, body);
    try {
      return jsonDecode(response.body) as Map<String, dynamic>;
    } on FormatException {
      throw FeedbackServiceFailure(
        'The feedback service answered HTTP ${response.statusCode}',
        statusCode: response.statusCode,
      );
    }
  }

  /// The answer as sent, for one that is not JSON, such as a picture. Throws
  /// what the service answered when it refused.
  Future<http.Response> send(
    String method,
    String path, [
    Map<String, Object?>? body,
  ]) async {
    final request = http.Request(
      method,
      Uri.parse('${await _reachableUrl()}$path'),
    )..headers['Authorization'] = 'Bearer $password';
    if (body != null) request.body = jsonEncode(body);
    final http.Response response;
    try {
      response = await http.Response.fromStream(
        await httpClient.send(request).timeout(_requestTimeout),
      );
    } on Exception catch (error) {
      throw FeedbackServiceFailure(
        'The feedback service did not answer: $error',
      );
    }
    if (response.statusCode >= 400) {
      throw FeedbackServiceFailure(
        _refusal(response),
        statusCode: response.statusCode,
      );
    }
    return response;
  }

  /// Why the service refused. A proxy or a server on its way up answers with
  /// no JSON.
  String _refusal(http.Response response) {
    try {
      return '${(jsonDecode(response.body) as Map<String, dynamic>)['error']}';
    } on FormatException {
      return 'The feedback service answered HTTP ${response.statusCode}';
    }
  }

  /// The service's count of arrivals (feedback and follow-ups) once it is not
  /// [seen], or after [wait], for what no arrival announces.
  Future<String> awaitArrival(
    String seen, {
    Duration wait = const Duration(minutes: 1),
  }) async {
    final DateTime deadline = DateTime.now().add(wait);
    String count;
    do {
      count =
          '${(await get('/arrivals?after=${Uri.encodeQueryComponent(seen)}'))['arrivals']}';
    } while (count == seen && DateTime.now().isBefore(deadline));
    return count;
  }
}
