import 'served_feedback.dart';

/// One session as `claude agents` lists it.
class const ClaudeSession({
  required final String id,
  final String? sessionId,
  final String? name,
  final String? state,
  final String? status,
  final int? pid,

  /// In milliseconds.
  final int? startedAt,
  final String? cwd,

  /// Whether it works in a copy of the code of its own.
  final bool isIsolated = false,
}) {
  /// A session just started need not read as working yet; one blocked for
  /// longer waits for the user and takes no part of the model's limits.
  static const _startsWithin = Duration(minutes: 5);

  factory fromJson(Map<String, dynamic> json) => ClaudeSession(
    id: json['id'] as String? ?? '',
    sessionId: json['sessionId'] as String?,
    name: json['name'] as String?,
    state: json['state'] as String?,
    status: json['status'] as String?,
    pid: json['pid'] as int?,
    startedAt: json['startedAt'] as int?,
    cwd: json['cwd'] as String?,
  );

  ClaudeSession isolated(bool isIsolated) => ClaudeSession(
    id: id,
    sessionId: sessionId,
    name: name,
    state: state,
    status: status,
    pid: pid,
    startedAt: startedAt,
    cwd: cwd,
    isIsolated: isIsolated,
  );

  /// While any session is, the Mac is not idle.
  bool get isWorkingOnFeedback =>
      (name?.startsWith('Feedback ') ?? false) && state == 'working';

  /// Claude Code calls a session `done` once its turn ends, also while the
  /// background work that will resume it still runs: it reads as `busy` for as
  /// long as that does.
  bool get isOver =>
      state == 'failed' ||
      state == 'stopped' ||
      (state == 'done' && status != 'busy');

  /// Whether nothing is left for its process to do, so that it may be stopped
  /// once it has been quiet: it runs, is not busy, and either is [isOver] or
  /// had items among [all] which are all resolved, whatever Claude Code calls
  /// it then. Its items are those it was started for, has or handed over.
  bool isFinishedWithItsWork(List<ServedFeedback> all) {
    if (!(name?.startsWith('Feedback ') ?? false) ||
        pid == null ||
        status != 'idle') {
      return false;
    }
    if (isOver) return true;
    final List<ServedFeedback> its = [
      for (final item in all)
        if (item.sessionName == name ||
            item.claudeSession == id ||
            item.supersededSessions.contains(id))
          item,
    ];
    return its.isNotEmpty && its.every((item) => item.isResolved);
  }

  /// Whether it counts against the limit on those working at once. One waiting
  /// for the release train or a deploy keeps its place, as it goes on by itself.
  /// Claude Code can go on calling a session `working` for hours after its last
  /// turn, so an idle one counts only while [sessionsWithOpenItems], the ids of
  /// those with unresolved feedback, has it.
  bool takesASlot(Set<String?> sessionsWithOpenItems, DateTime now) {
    if (!(name?.startsWith('Feedback ') ?? false) || isOver) return false;
    if (startedAt != null &&
        now.millisecondsSinceEpoch - startedAt! <
            _startsWithin.inMilliseconds) {
      return true;
    }
    if (status == 'idle' && !sessionsWithOpenItems.contains(id)) return false;
    return state != 'blocked';
  }
}

extension SessionsOfFeedback on List<ClaudeSession> {
  ClaudeSession? withId(String? claudeSession) =>
      where((session) => session.id == claudeSession).firstOrNull;

  /// The session last started for [feedback], or null when none here was.
  ClaudeSession? latestOf(ServedFeedback feedback) {
    final List<ClaudeSession> its =
        where((session) => session.name == feedback.sessionName).toList()..sort(
          (left, right) =>
              (left.startedAt ?? 0).compareTo(right.startedAt ?? 0),
        );
    return its.lastOrNull;
  }
}
