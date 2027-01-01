// What the feedback service and the programs of a session must agree on.

/// The answer to a build review that lets it ship.
const shipItAnswer = 'Ship it';

/// How many designs a design-first item is shown.
const designCount = 5;

/// The platform of feedback the factory files to improve itself, which waits
/// behind all that the user sent.
const selfImprovementPlatform = 'self-improvement';

/// The follow-ups of a served item that no session has been told of.
List<Map<String, dynamic>> unreadFollowUpsIn(Map<String, dynamic> feedback) => [
  for (final message in feedback['conversation'] as List<dynamic>? ?? const [])
    if (message case {'kind': 'followUp'} when message['isRead'] != true)
      message as Map<String, dynamic>,
];
