/// Who asked for a build, as it is named to people and agents in build lock
/// listings and logs.
///
/// Clients send their name in [headerName]; a request without one is
/// [unknownClient].
abstract final class BuildRequester() {
  static const headerName = 'X-Workbench-Requester';
  static const workbenchApp = 'Workbench app';
  static const iphoneApp = 'iPhone app';
  static const unknownClient = 'unknown client';

  static const _maxLabelLength = 80;
  static const _sessionIdPrefixLength = 12;

  /// The name of a CLI or MCP process ([entryPoint] is `CLI` or `MCP`).
  ///
  /// Inside a Claude session that is the session, so a waiting agent can see
  /// which other session holds the build lock.
  static String forProcess({
    required String entryPoint,
    required Map<String, String> environment,
  }) {
    final String sessionId = environment['CLAUDE_CODE_HOST_SESSION_ID'] ?? '';
    if (sessionId.isEmpty) return 'workbench $entryPoint';
    final String sessionPrefix = sessionId.length > _sessionIdPrefixLength
        ? sessionId.substring(0, _sessionIdPrefixLength)
        : sessionId;
    return 'Claude session $sessionPrefix ($entryPoint)';
  }

  /// The requester a request names in [headerName], or [unknownClient].
  static String fromHeader(String? headerValue) {
    final String label = (headerValue ?? '').trim();
    if (label.isEmpty) return unknownClient;
    if (label.length <= _maxLabelLength) return label;
    return label.substring(0, _maxLabelLength);
  }
}
