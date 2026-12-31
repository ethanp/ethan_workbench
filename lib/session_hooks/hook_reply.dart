/// What a hook gives back to Claude Code.
class const HookReply({
  /// JSON for Claude Code to act on; null to leave it alone.
  final Map<String, Object?>? output,

  /// Wakes the idle session and shows it this, by ending with exit code 2.
  final String? wakeNotice,
});
