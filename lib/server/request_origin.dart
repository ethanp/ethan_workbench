import 'package:shelf/shelf.dart';

import '../agents/open_agent_sessions.dart';
import '../build/build_requester.dart';

/// Who sent a request, by the headers [BuildRequester] names.
class const RequestOrigin({required final OpenAgentSessions openSessions}) {
  static String? sessionIdOf(Request request) =>
      request.headers[BuildRequester.sessionHeaderName];

  /// The title of the Claude session that sent it, or else the name it gives
  /// itself.
  Future<String> nameOf(Request request) async {
    final String? sessionId = sessionIdOf(request);
    if (sessionId != null) {
      for (final session in await openSessions.read()) {
        if (session.sessionId == sessionId) {
          return BuildRequester.forSession(session.name);
        }
      }
    }
    return BuildRequester.fromHeader(
      request.headers[BuildRequester.headerName],
    );
  }
}
