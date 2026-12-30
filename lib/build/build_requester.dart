/// Who asked for a build, as it is named to people and agents in build lock
/// listings, logs and past deploys.
///
/// Clients send their name in [headerName]; a request without one is
/// [unknownClient]. One from inside a Claude session also sends that session's
/// id in [sessionHeaderName], by which the daemon looks up its title.
abstract final class BuildRequester() {
  static const headerName = 'X-Workbench-Requester';
  static const sessionHeaderName = 'X-Workbench-Claude-Session';
  static const _sessionIdVariable = 'CLAUDE_CODE_SESSION_ID';
  static const workbenchApp = 'Workbench app';
  static const iphoneApp = 'iPhone app';
  static const unknownClient = 'unknown client';

  static const _maxLabelLength = 80;
  static const _sessionIdPrefixLength = 8;

  /// The name of a CLI or MCP process ([entryPoint] is `CLI` or `MCP`).
  ///
  /// Inside a Claude session that is the start of the session's id, which
  /// stands in when the daemon cannot find its title.
  static String forProcess({
    required String entryPoint,
    required Map<String, String> environment,
  }) {
    final String sessionId = sessionIdIn(environment) ?? '';
    if (sessionId.isEmpty) return 'workbench $entryPoint';
    final String sessionPrefix = sessionId.length > _sessionIdPrefixLength
        ? sessionId.substring(0, _sessionIdPrefixLength)
        : sessionId;
    return 'Claude session $sessionPrefix ($entryPoint)';
  }

  /// The Claude session a process with this [environment] runs in, or null.
  static String? sessionIdIn(Map<String, String> environment) =>
      environment[_sessionIdVariable];

  /// How a session is named once its title is known.
  static String forSession(String title) => 'Claude session “$title”';

  /// The requester a request names in [headerName], or [unknownClient].
  static String fromHeader(String? headerValue) {
    final String label = (headerValue ?? '').trim();
    if (label.isEmpty) return unknownClient;
    if (label.length <= _maxLabelLength) return label;
    return label.substring(0, _maxLabelLength);
  }
}
