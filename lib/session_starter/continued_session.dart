import 'dart:convert';
import 'dart:io';

import 'claude_session.dart';
import 'served_feedback.dart';

/// Claude keeps what a session has read ready for an hour after its last
/// request. Later than this, going on costs as much as starting over.
const _staysReady = Duration(minutes: 55);

/// The session of [sessions] that goes on with waiting [feedback], or null for
/// a new one. It asked the review that was answered, still runs, is not in the
/// middle of a turn, and is recent enough. One that was stopped, as after it did
/// not respond to an answer, no longer runs, so it is never tried twice.
Future<ClaudeSession?> continuedSessionAmong(
  ServedFeedback feedback, {
  required List<ClaudeSession> sessions,

  /// When it last asked the model something.
  required Future<DateTime?> Function(ClaudeSession session) lastRequestAt,
  required DateTime now,
}) async {
  final Map<String, dynamic>? review = feedback.answeredReview;
  if (review == null) return null;
  final ClaudeSession? session = sessions.latestOf(feedback);
  if (session?.pid == null || session!.status != 'idle') return null;
  final DateTime? requestedAt = await lastRequestAt(session);
  // The asker closed its turn after asking. An earlier session did not.
  final bool isAsker =
      requestedAt != null &&
      !requestedAt.isBefore(DateTime.parse(review['askedAt'] as String));
  return isAsker && now.difference(requestedAt) < _staysReady ? session : null;
}

/// What the session is told. The answer itself stays out, as every message of
/// the user's does.
String tellOfAnswer(ServedFeedback feedback) =>
    'The user answered the review you asked for, and you go on with this item, in the same copy of the code. Read the '
    'answer with the feedback MCP\'s get_feedback, which also says which step the item is at now: Design, Build or Ship. '
    'Write a plan for that step with report_plan, do only that step as your instructions say, then end your turn.'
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
Future<DateTime?> lastModelRequestAt(File transcript) async {
  if (!transcript.existsSync()) return null;
  for (final line in (await transcript.readAsString()).split('\n').reversed) {
    if (!line.contains('"usage"')) continue;
    final Object? entry;
    try {
      entry = jsonDecode(line);
    } on FormatException {
      continue; // The last line may still be being written.
    }
    if (entry
        case {
          'type': 'assistant',
          'timestamp': final String at,
          'message': {'usage': {'output_tokens': final int written}},
        }
        when written > 0) {
      return DateTime.parse(at);
    }
  }
  return null;
}
