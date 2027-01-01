/// What the Claude apps know a Claude Code session on the Mac by.
class const ClaudeAppSession({
  /// `session_...`, which Remote Control gives it; null while that is off.
  final String? remoteControlId,

  /// `local_...`, for a session the Claude Mac app started itself.
  final String? desktopId,
}) {
  factory fromJson(Map<String, dynamic> json) => ClaudeAppSession(
    remoteControlId: json['remoteControlId'] as String?,
    desktopId: json['desktopId'] as String?,
  );

  /// Null for a session neither app can reach.
  static ClaudeAppSession? fromIds({
    Object? remoteControlId,
    Object? desktopId,
  }) => remoteControlId is String || desktopId is String
      ? ClaudeAppSession(
          remoteControlId: remoteControlId as String?,
          desktopId: desktopId as String?,
        )
      : null;

  Map<String, String> toJson() => {
    'remoteControlId': ?remoteControlId,
    'desktopId': ?desktopId,
  };

  /// Opens it in the Claude Mac app.
  Uri get macAppLink =>
      Uri.parse('claude://claude.ai/epitaxy/${desktopId ?? remoteControlId}');

  /// A universal link, which the Claude iOS app opens. Null without Remote
  /// Control: the phone cannot reach a session that is only on the Mac.
  Uri? get iosAppLink => remoteControlId == null
      ? null
      : Uri.parse('https://claude.ai/code/$remoteControlId');
}
