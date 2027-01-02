import 'dart:convert';
import 'dart:io';

import 'claude_session.dart';
import 'served_feedback.dart';

/// Claude keeps what a session has read ready for an hour after its last
/// request. Later than this, going on costs as much as starting over.
const _staysReady = Duration(minutes: 55);

/// The session of [sessions] that goes on with waiting [feedback], or null for
/// a new one. It asked the review that was answered, no other has had the item
/// since, it is not in the middle of a turn, and is recent enough. It may have
/// been stopped since it asked.
Future<ClaudeSession?> continuedSessionAmong(
  ServedFeedback feedback, {
  required List<ClaudeSession> sessions,

  /// When it last asked the model something.
  required Future<DateTime?> Function(ClaudeSession session) lastRequestAt,
  required DateTime now,
}) async {
  if (feedback.answeredReview == null) return null;
  final ClaudeSession? session = sessions.withId(feedback.reviewAskerSession);
  if (session?.sessionId == null) return null;
  if (session!.pid != null && session.status != 'idle') return null;
  final DateTime? requestedAt = await lastRequestAt(session);
  if (requestedAt == null) return null;
  return now.difference(requestedAt) < _staysReady ? session : null;
}

/// What the session is told. The answer itself stays out, as every message of
/// the user's does.
String tellOfAnswer(ServedFeedback feedback) =>
    'The user answered the review you asked for, and you go on with this item, in the same copy of the code. Read the '
    'answer with the feedback MCP\'s get_feedback, which also says which step the item is at now: Design, Build or Ship. '
    'Write a plan for that step with report_plan, do only that step as your instructions say, then end your turn.'
    '\n\nFeedback id: ${feedback.id}';

/// What a session is told when the user answered its question after its hook was
/// gone. The answer stays out, as every message of the user's does.
String tellOfAnsweredQuestion(ServedFeedback feedback) =>
    'The user answered the question you asked, and you go on now, in the same copy of the code. Time may have passed since '
    'you asked: check what it left before you build on it. Read the answer with the feedback MCP\'s get_feedback, in what was '
    'said since, do not ask the same again, and carry on with the job.'
    '\n\nFeedback id: ${feedback.id}';

/// What a session is told when it goes on after it was stopped to make room for
/// an urgent item.
String tellOfResume(ServedFeedback feedback, List<String> itemIds) =>
    'You were stopped to give your work slot to an urgent item, and you go on now, in the same copy of the code. Whatever '
    'command was running was cut off: check what it left, a git lock file or half-written change included, before you run it '
    'again. Read each item with the feedback MCP\'s get_feedback for anything said since, then carry on with the job. It is '
    'on: ${itemIds.join(', ')}'
    '\n\nFeedback id: ${feedback.id}';

/// What a session is told when it is continued after being interrupted. The
/// progress hook knows by the id line that the user did not type it.
String tellOfInterrupt(ServedFeedback feedback, List<String> unreadIds) =>
    'The user stopped what you were doing so that you read their follow-up now. Whatever command was running was cut off: '
    'check what it left before you run it again. Read the follow-up with the feedback MCP\'s get_feedback, do what it asks, '
    'then carry on with the job. It is on: ${unreadIds.join(', ')}'
    '\n\nFeedback id: ${feedback.id}';

/// When the session itself, not a subagent of it, last had a reply from the
/// model; null when it never did. Claude Code writes some replies itself, such
/// as after an error, which use nothing.
Future<DateTime?> lastModelRequestAt(File transcript) => _lastEntryAt(
  transcript,
  marker: '"usage"',
  timeOf: (entry) => switch (entry) {
    {
      'type': 'assistant',
      'timestamp': final String at,
      'message': {'usage': {'output_tokens': final int written}},
    }
        when written > 0 =>
      at,
    _ => null,
  },
);

/// When the conversation last got a message or a reply, what a session is
/// resumed with included; null when it has none. Claude Code also appends
/// records of its own to a quiet one, which do not count.
Future<DateTime?> lastConversationEntryAt(File transcript) => _lastEntryAt(
  transcript,
  marker: '"timestamp"',
  timeOf: (entry) => switch (entry) {
    {'type': 'user' || 'assistant', 'timestamp': final String at} => at,
    _ => null,
  },
);

Future<DateTime?> _lastEntryAt(
  File transcript, {
  required String marker,
  required String? Function(Object? entry) timeOf,
}) async {
  if (!transcript.existsSync()) return null;
  for (final line in (await transcript.readAsString()).split('\n').reversed) {
    if (!line.contains(marker)) continue;
    final Object? entry;
    try {
      entry = jsonDecode(line);
    } on FormatException {
      continue; // The last line may still be being written.
    }
    if (timeOf(entry) case final String at) return DateTime.parse(at);
  }
  return null;
}
