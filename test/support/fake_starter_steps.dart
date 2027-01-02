import 'package:workbench/session_bays/bay_hold.dart';
import 'package:workbench/session_starter/claude_session.dart';
import 'package:workbench/session_starter/served_feedback.dart';
import 'package:workbench/session_starter/session_router.dart';
import 'package:workbench/session_starter/session_starter.dart';

/// Claude Code and the copies of the code, as a test says they behave. Every
/// session it knows of reads as [state] with [status]; null [state] lists none.
class FakeStarterSteps implements StarterSteps {
  final List<String> started = [];
  final List<String> stopped = [];
  final List<String> removed = [];
  final List<(String, String)> shared = [];
  final List<String> resumed = [];
  final List<String> prompts = [];
  final List<List<(String, int)>> asked = [];

  String? state = 'working';
  String? status;
  final Set<String> knownSessions = {};

  /// Given instead of [knownSessions] read as [state].
  List<ClaudeSession>? listing;

  /// What the next starts answer, in order; then the last again.
  List<String> newSessionIds = ['aaaa1111', 'bbbb2222'];
  bool isIsolated = true;

  String? picks;
  ClaudeSession? asker;
  String? held;
  List<BayHold> shippingHolds = const [];

  /// When each session's conversation last got something, by its id.
  final Map<String, DateTime> conversationAt = {};
  Object? startFailure;

  /// Runs while a session starts, before the service hears that it has.
  Future<void> Function(ServedFeedback feedback)? whileStarting;
  Object? stopFailure;
  Object? resumeFailure;
  Object? shareFailure;
  Route Function(List<JoinableSession> sessions)? router;

  @override
  Future<({String? claudeSession, bool isIsolated})> startSession(
    ServedFeedback feedback,
  ) async {
    await whileStarting?.call(feedback);
    if (startFailure case final Object failure) throw failure;
    final String claudeSession = newSessionIds.length > 1
        ? newSessionIds.removeAt(0)
        : newSessionIds.first;
    started.add(feedback.id);
    knownSessions.add(claudeSession);
    return (claudeSession: claudeSession, isIsolated: isIsolated);
  }

  @override
  Future<Route> chooseSession(
    ServedFeedback feedback,
    List<JoinableSession> sessions,
  ) async {
    asked.add([
      for (final session in sessions)
        (session.claudeSession, session.items.length),
    ]);
    if (router case final router?) return router(sessions);
    final JoinableSession? session = sessions
        .where((each) => each.claudeSession == picks)
        .firstOrNull;
    return session == null
        ? const Route()
        : Route(session: session, reason: 'Shares the set list.');
  }

  @override
  Future<void> shareCopy(ServedFeedback feedback, ServedFeedback other) async {
    if (shareFailure case final Object failure) throw failure;
    shared.add((feedback.id, other.id));
  }

  @override
  Future<List<ClaudeSession>> claudeSessions() async =>
      listing ??
      [
        if (state != null)
          for (final id in knownSessions)
            ClaudeSession(
              id: id,
              sessionId: '$id-0000',
              state: state,
              status: status,
            ),
      ];

  @override
  Future<void> stopSession(String claudeSession) async {
    if (stopFailure case final Object failure) throw failure;
    stopped.add(claudeSession);
  }

  @override
  Future<void> resumeSession(ClaudeSession session, String prompt) async {
    if (resumeFailure case final Object failure) throw failure;
    resumed.add(session.id);
    prompts.add(prompt);
  }

  @override
  Future<void> removeSession(String claudeSession) async =>
      removed.add(claudeSession);

  @override
  Future<DateTime?> lastConversationAt(ClaudeSession session) async =>
      conversationAt[session.id];

  @override
  Future<ClaudeSession?> sessionToContinue(
    ServedFeedback feedback,
    DateTime now,
  ) async => asker;

  @override
  Future<String?> holdReason() async => held;

  String? campaignHold;

  @override
  Future<String?> campaignHoldReason() async => campaignHold;

  Map<String, String> heads = const {};

  @override
  Future<Map<String, String>> repoHeads() async => heads;

  @override
  Future<List<BayHold>> bayHolds() async => shippingHolds;
}
