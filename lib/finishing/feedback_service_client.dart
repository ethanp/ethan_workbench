import 'dart:convert';

import 'package:http/http.dart' as http;

import 'finishing_steps.dart';

/// The feedback service, as a program on this Mac calls it: at the first of its
/// addresses that answers, which changes as the Mac changes networks.
class FeedbackServiceClient({
  /// Most preferred first.
  required final List<String> urls,
  required final String password,
  required final http.Client httpClient,
}) {
  static const _routeTimeout = Duration(seconds: 2);
  static const _requestTimeout = Duration(seconds: 30);

  Future<String> _reachableUrl() async {
    for (final url in urls) {
      try {
        final response = await httpClient
            .get(Uri.parse('$url/health'))
            .timeout(_routeTimeout);
        if (response.statusCode == 200) return url;
      } on Exception {
        continue;
      }
    }
    throw const FinishingFailure(
      'The feedback service did not answer at any of its addresses.',
    );
  }

  Future<Map<String, dynamic>> get(String path) => _send('GET', path);

  Future<Map<String, dynamic>> post(
    String path,
    Map<String, Object?> body,
  ) => _send('POST', path, body);

  Future<Map<String, dynamic>> _send(
    String method,
    String path, [
    Map<String, Object?>? body,
  ]) async {
    final request =
        http.Request(method, Uri.parse('${await _reachableUrl()}$path'))
          ..headers['Authorization'] = 'Bearer $password';
    if (body != null) request.body = jsonEncode(body);
    final response = await http.Response.fromStream(
      await httpClient.send(request).timeout(_requestTimeout),
    );
    final payload = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode >= 400) {
      throw FinishingFailure('${payload['error']}');
    }
    return payload;
  }
}
