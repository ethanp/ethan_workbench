import 'package:ethan_utils/headless.dart';

import '../feedback/session_progress.dart';
import '../session_starter/served_feedback.dart';
import 'agent_work.dart';

const _log = ELogger('FeedbackSessionPlans');

/// The plan of each session on feedback. The feedback service alone keeps those,
/// from what sessions report to it, so they are read there and nowhere else.
class FeedbackSessionPlans({
  /// The items that are not resolved, as the service serves them.
  required final Future<List<ServedFeedback>> Function() fetchOpenFeedback,
  final Duration _answerLimit = const Duration(seconds: 3),
}) {
  /// Said once for each time the service is out of reach, not at every poll.
  bool _isOutOfReach = false;

  /// The items whose progress could not be read, each warned of once.
  final Set<String> _warnedOf = {};

  /// What the service holds now; null when it cannot be reached.
  Future<List<ServedFeedback>?> read() async {
    try {
      final List<ServedFeedback> openFeedback = await fetchOpenFeedback()
          .timeout(_answerLimit);
      _isOutOfReach = false;
      return openFeedback;
    } catch (error, stackTrace) {
      if (!_isOutOfReach) {
        _log.warn('Could not read the plans of feedback', error, stackTrace);
      }
      _isOutOfReach = true;
      return null;
    }
  }

  /// [agents] with the plan of each one's feedback in [openFeedback]. Without
  /// that, none is shown rather than an old one.
  List<AgentWork> addTo(
    List<AgentWork> agents,
    List<ServedFeedback>? openFeedback,
  ) => [
    for (final agent in agents)
      switch (_progressOn(agent, openFeedback ?? const [])) {
        final progress? when progress.plan.isNotEmpty => agent.showing(
          agent.progress.planned(progress.plan, beganAt: progress.planBeganAt),
        ),
        _ => agent,
      },
  ];

  FeedbackProgress? _progressOn(
    AgentWork agent,
    List<ServedFeedback> openFeedback,
  ) {
    final List<ServedFeedback> having = openFeedback.whereL(
      (feedback) => switch (feedback.claudeSession) {
        final String claudeSession when claudeSession.isNotEmpty =>
          agent.sessionId.startsWith(claudeSession),
        // No session has it now: the one started on it showed what there is.
        _ => feedback.sessionName == agent.name,
      },
    );
    // Of several, the one it was started on, as the Agents tab names it.
    final ServedFeedback? feedback =
        having
            .where((feedback) => feedback.sessionName == agent.name)
            .firstOrNull ??
        having.firstOrNull;
    if (feedback == null) return null;
    // Items worked as one have one plan, on the one that leads.
    final ServedFeedback? planned = feedback.jointWithId == null
        ? feedback
        : openFeedback
              .where((other) => other.id == feedback.jointWithId)
              .firstOrNull;
    final Map<String, dynamic>? progress = planned?.progress;
    if (progress == null) return null;
    try {
      return FeedbackProgress.fromJson(progress);
    } catch (error, stackTrace) {
      // One item's progress must not take the whole answer with it.
      if (_warnedOf.add(planned!.id)) {
        _log.warn('Cannot read the plan of ${planned.id}', error, stackTrace);
      }
      return null;
    }
  }
}
