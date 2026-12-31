import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../build/build_requester.dart';
import 'workbench_package.dart';

/// A command that did not succeed. The message is for the user (the CLI
/// prints it on stderr, the MCP server returns it as a tool error); usage
/// mistakes are failures whose message includes the usage text.
class const CommandFailure(final String message, {final int exitCode = 1})
    implements Exception;

/// The daemon is not there to answer, or not yet ready to.
class const _DaemonUnreachable([
  super.message = WorkbenchDaemonClient.daemonDownHint,
]) extends CommandFailure;

/// HTTP to the workbench daemon on loopback.
///
/// Request methods return the response on success and throw
/// [CommandFailure] otherwise (daemon down, timeout, HTTP error).
class WorkbenchDaemonClient({
  required final WorkbenchPackage workbenchPackage,
  required final http.Client httpClient,

  /// How build lock listings name this process; see [BuildRequester].
  final String requestedBy = BuildRequester.unknownClient,

  /// The Claude session this process runs in; null outside one.
  final String? claudeSessionId,

  /// How long [getPolling] waits for a daemon that does not answer: a restart,
  /// which compiles the daemon before it listens again.
  final Duration restartLimit = const Duration(minutes: 3),
}) {
  static const daemonDownHint =
      'Workbench daemon is not running. Start it with:\n'
      '  Flutter/workbench/scripts/workbench daemon start';

  int get port =>
      int.tryParse(workbenchPackage.env('SERVER_PORT') ?? '') ?? 8787;

  String get baseUrl => 'http://127.0.0.1:$port';

  Map<String, String> get _headers {
    final password = workbenchPackage.env('SERVER_PASSWORD') ?? '';
    return {
      'Content-Type': 'application/json',
      BuildRequester.headerName: requestedBy,
      BuildRequester.sessionHeaderName: ?claudeSessionId,
      if (password.isNotEmpty) 'Authorization': 'Bearer $password',
    };
  }

  Future<bool> get isHealthy async {
    try {
      final response = await httpClient
          .get(Uri.parse('$baseUrl/health'))
          .timeout(const Duration(seconds: 1));
      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// With [notFoundOk] a 404 is returned instead of thrown.
  Future<http.Response> get(
    String path, {
    bool notFoundOk = false,
    Duration? timeout,
  }) async {
    final response = await _send(
      () => httpClient.get(Uri.parse('$baseUrl$path'), headers: _headers),
      path: path,
      timeout: timeout,
      acceptedStatus: notFoundOk ? 404 : null,
    );
    return response!;
  }

  /// With [conflictOk] a 409 is returned instead of thrown.
  Future<http.Response> post(
    String path, {
    Map<String, Object?> body = const {},
    bool conflictOk = false,
  }) async {
    final response = await _send(
      () => httpClient.post(
        Uri.parse('$baseUrl$path'),
        headers: _headers,
        body: jsonEncode(body),
      ),
      path: path,
      acceptedStatus: conflictOk ? 409 : null,
    );
    return response!;
  }

  Future<http.Response> delete(String path) async {
    final response = await _send(
      () => httpClient.delete(Uri.parse('$baseUrl$path'), headers: _headers),
      path: path,
    );
    return response!;
  }

  /// [get] for a status that is polled until it settles: a timed-out poll, or
  /// a daemon away for no longer than [restartLimit], is retried every 2s,
  /// reported through [onRetry]; real failures throw. Giving up on a request
  /// does not stop the daemon working on it, so the timeout is far above what a
  /// busy daemon takes to answer.
  Future<http.Response> getPolling(
    String path, {
    required void Function(String line) onRetry,
    bool notFoundOk = false,
  }) async {
    Stopwatch? away;
    while (true) {
      try {
        final response = await _send(
          () => httpClient.get(Uri.parse('$baseUrl$path'), headers: _headers),
          path: path,
          timeout: const Duration(seconds: 60),
          quietOnTimeout: true,
          acceptedStatus: notFoundOk ? 404 : null,
        );
        if (response != null) return response;
        onRetry('status poll timed out; retrying');
      } on _DaemonUnreachable {
        if (away == null) {
          onRetry('the daemon is not answering; waiting for it to come back');
        }
        away ??= Stopwatch()..start();
        if (away.elapsed >= restartLimit) rethrow;
      }
      await Future<void>.delayed(const Duration(seconds: 2));
    }
  }

  /// Null only for a timeout when [quietOnTimeout].
  Future<http.Response?> _send(
    Future<http.Response> Function() request, {
    required String path,
    Duration? timeout,
    bool quietOnTimeout = false,
    int? acceptedStatus,
  }) async {
    try {
      final pending = request();
      final response = timeout == null
          ? await pending
          : await pending.timeout(timeout);
      final succeeded = response.statusCode >= 200 && response.statusCode < 300;
      if (succeeded || response.statusCode == acceptedStatus) return response;
      if (response.statusCode == HttpStatus.serviceUnavailable) {
        throw _DaemonUnreachable(_errorMessage(response));
      }
      throw CommandFailure(_errorMessage(response));
    } on TimeoutException {
      if (quietOnTimeout) return null;
      throw CommandFailure('Timed out waiting for $baseUrl$path');
    } on SocketException {
      throw const _DaemonUnreachable();
    } on http.ClientException {
      // A connection the daemon closed on its way out.
      throw const _DaemonUnreachable();
    }
  }

  String _errorMessage(http.Response response) {
    try {
      final payload = jsonDecode(response.body);
      final error = payload is Map<String, dynamic> ? payload['error'] : null;
      if (error is String && error.isNotEmpty) return error;
    } on FormatException {
      // Non-JSON error body (proxy page, empty): fall back to the status code.
    }
    return 'HTTP ${response.statusCode}';
  }
}
