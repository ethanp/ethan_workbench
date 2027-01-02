import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:ethan_utils/headless.dart';
import 'package:shelf/shelf.dart';

import '../build/build_requester.dart';
import '../deploy/deploy.dart';
import 'request_route.dart';

const _log = ELogger('DeployHttp');

/// How often the log names the same device that still asks directly.
const _nameDirectCallerEvery = Duration(hours: 1);

/// Logs meaningful traffic, with the route it came by; skips noisy job/health
/// polls from the phone UI. A device that asks directly rather than through the
/// home server is named even if it only polls, since the daemon can stop
/// listening on the network once there are none.
Middleware quietRequestLog() {
  final Map<String, DateTime> directCallersNamedAt = {};
  void nameDirectCaller(Request request) {
    if (RequestRoute.of(request) != RequestRoute.anotherDevice) return;
    final String requester = BuildRequester.fromHeader(
      request.headers[BuildRequester.headerName],
    );
    final String caller =
        '$requester at ${RequestRoute.addressOfCaller(request)?.address}';
    final DateTime now = clock.now();
    final DateTime? namedAt = directCallersNamedAt[caller];
    if (namedAt != null && now.difference(namedAt) < _nameDirectCallerEvery) {
      return;
    }
    directCallersNamedAt[caller] = now;
    _log.warn(
      'Asked ${RequestRoute.anotherDevice.logName}, not through the home '
      'server: $caller, for ${request.method} ${request.requestedUri.path}',
    );
  }

  return (Handler innerHandler) {
    return (Request request) async {
      nameDirectCaller(request);
      final String routeName = RequestRoute.of(request).logName;
      final startedAt = DateTime.now();
      final requestBody = await _readMutableRequestBody(request);
      final effectiveRequest = requestBody == null
          ? request
          : request.change(body: requestBody);
      final requestDetail = _deployRequestDetailForLog(
        effectiveRequest.requestedUri.path,
        requestBody,
      );
      final response = await innerHandler(effectiveRequest);
      if (!_shouldLogRequest(effectiveRequest, response)) return response;

      final elapsed = DateTime.now().difference(startedAt);
      final path = effectiveRequest.requestedUri.path;
      if (response.statusCode < 400) {
        _log.log(
          '${startedAt.toIso8601String()}  '
          '${elapsed.toString().padLeft(15)} '
          '${effectiveRequest.method.padRight(7)} '
          '[${response.statusCode}] '
          '$path $routeName'
          '${requestDetail == null ? '' : ' — $requestDetail'}',
        );
        return response;
      }

      final responseBody = await response.readAsString();
      final errorDetail = _errorDetailForLog(responseBody);
      final details = [?requestDetail, ?errorDetail].join(' — ');
      _log.warn(
        '${startedAt.toIso8601String()}  '
        '${elapsed.toString().padLeft(15)} '
        '${effectiveRequest.method.padRight(7)} '
        '[${response.statusCode}] '
        '$path $routeName'
        '${details.isEmpty ? '' : ' — $details'}',
      );
      return response.change(body: responseBody);
    };
  };
}

Future<String?> _readMutableRequestBody(Request request) async {
  if (request.method != 'POST' && request.method != 'PUT') return null;
  return request.readAsString();
}

String? _deployRequestDetailForLog(String path, String? body) {
  if (path != '/deploy' || body == null || body.isEmpty) return null;
  try {
    final payload = jsonDecode(body) as Map<String, dynamic>;
    final projectId = payload['projectId'] as String?;
    if (projectId == null || projectId.isEmpty) return null;
    final platform = payload['platform'] as String? ?? 'ios';
    final deployJson = payload['deploy'];
    final deploy = deployJson is Map<String, dynamic>
        ? Deploy.fromJson(deployJson)
        : null;
    final force = deploy?.force ?? (payload['force'] as bool? ?? false);
    final detail = '$projectId ${deploy?.platform.name ?? platform}';
    final flags = [
      if (force) 'force',
      if (deploy != null && deploy.installStep.existingBuild)
        deploy.install.logDetail,
    ].join(' ');
    if (flags.isEmpty) return detail;
    return '$detail $flags';
  } catch (_) {
    return null;
  }
}

String? _errorDetailForLog(String body) {
  if (body.isEmpty) return null;
  try {
    final payload = jsonDecode(body);
    if (payload is Map<String, dynamic>) {
      final errorMessage = payload['error'];
      if (errorMessage is String && errorMessage.isNotEmpty) {
        return errorMessage;
      }
    }
  } catch (_) {
    // Fall through to raw body.
  }
  const maxLength = 200;
  if (body.length <= maxLength) return body;
  return '${body.substring(0, maxLength)}…';
}

bool _shouldLogRequest(Request request, Response response) {
  final path = request.requestedUri.path;
  // Quiet regardless of status — phone polls these every couple seconds,
  // including expected 404 when nothing is active.
  if (request.method == 'GET' && path == '/health') return false;
  // Opened once and then kept.
  if (path == '/jobs/events' || path == '/runs/events') return true;
  if (request.method == 'GET' && path.startsWith('/jobs/')) return false;
  if (request.method == 'GET' &&
      (path == '/runs' || path.startsWith('/runs/'))) {
    return false;
  }
  if (request.method == 'GET' && path.startsWith('/repos/submissions/')) {
    return false;
  }
  return true;
}
