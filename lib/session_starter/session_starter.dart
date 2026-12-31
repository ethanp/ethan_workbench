import '../feedback_service/feedback_service_client.dart';
import 'claude_session.dart';
import 'continued_session.dart';
import 'served_feedback.dart';
import 'session_router.dart';

/// What the session starter does on this Mac, apart from telling the service.
abstract interface class StarterSteps {
  /// Resolves to the session's id for Claude Code and whether it works in a
  /// copy of its own. Rejects if no session began, and the feedback then waits
  /// for the next pass.
  Future<({String? claudeSession, bool isIsolated})> startSession(
    ServedFeedback feedback,
  );

  Future<Route> chooseSession(
    ServedFeedback feedback,
    List<JoinableSession> sessions,
  );

  /// Lets [feedback] into the copy that [other] has.
  Future<void> shareCopy(ServedFeedback feedback, ServedFeedback other);

  /// All that Claude Code lists.
  Future<List<ClaudeSession>> claudeSessions();

  /// Resolves once it no longer runs, and rejects if it still does.
  Future<void> stopSession(String claudeSession);

  /// Continues a stopped one under the same id, and rejects if it cannot.
  Future<void> resumeSession(ClaudeSession session, String prompt);

  Future<void> removeSession(String claudeSession);

  /// When its conversation last got a message or a reply; null when that is not
  /// known.
  Future<DateTime?> lastConversationAt(ClaudeSession session);

  /// The session that goes on with [feedback], or null for a new one.
  Future<ClaudeSession?> sessionToContinue(
    ServedFeedback feedback,
    DateTime now,
  );

  /// Why no session can start or go on now, or null. The limit on sessions at
  /// work is on taking up new work: what goes on from the user's answer does not
  /// wait for a place.
  Future<String?> reasonNotToStart(
    Set<String?> sessionsWithOpenItems, {
    required bool isAnswer,
  });
}

/// What one start came to. With [isAsked] the user was asked which session
/// takes it; [reason] is set when a session already at work took it.
class const StartedWork({
  required final String feedbackId,
  final String? claudeSession,
  final String? reason,
  final bool isContinued = false,
  final bool isAsked = false,
}) {
  String get logLine {
    if (isAsked) return 'asked which session takes $feedbackId';
    if (reason != null) {
      return 'gave $feedbackId to session $claudeSession: $reason';
    }
    return isContinued
        ? 'continued session $claudeSession on the answer to $feedbackId'
        : 'started a session for $feedbackId';
  }
}

/// Finds a Claude Code session for each piece of feedback that waits for one: a
/// session already at work that it fits, the one that asked the review the user
/// has answered, or a new one. First stops those the user asked to have
/// stopped, and interrupts those asked to read a follow-up now.
class SessionStarter({
  required final FeedbackServiceClient feedbackService,
  required final StarterSteps steps,
  required final void Function(String line) log,
}) {
  static const stuckStep = 'Stuck before it began. It waits for you on the Mac';

  /// A session that works has reported its first tool call by then.
  static const _beginsWithin = Duration(minutes: 2);

  /// Its own report of how it ended has arrived by then, if one is coming.
  static const _reportsEndWithin = Duration(minutes: 2);

  /// Feedback given to a session at work is read at its next step. One that
  /// ended just then is woken for it by now, or never will be.
  static const _wakesWithin = Duration(seconds: 30);

  /// Longer than nearly any one step. Past it, a new session is quicker.
  static const _readsWithin = Duration(minutes: 10);

  /// An idle session's process holds hundreds of MB, and Claude Code itself
  /// ends one only after 8 hours.
  static const _stopsAfterQuiet = Duration(minutes: 10);

  Future<List<ServedFeedback>> feedbackWith(String status) async => [
    for (final item
        in (await feedbackService.get('/feedback?status=$status'))['feedback']
            as List<dynamic>)
      ServedFeedback(item as Map<String, dynamic>),
  ];

  Future<void> _tell(
    ServedFeedback feedback,
    String what, [
    Map<String, Object?> body = const {},
  ]) => feedbackService.post('/feedback/${feedback.id}/$what', body);

  Future<ClaudeSession?> _sessionWith(String claudeSession) async =>
      (await steps.claudeSessions()).withId(claudeSession);

  /// Stops the sessions that are finished with their work and have been quiet
  /// for 10 minutes. Each keeps its conversation, and can be continued.
  Future<void> stopFinishedSessions({DateTime? now}) async {
    final DateTime passAt = now ?? DateTime.now();
    final List<ServedFeedback> all = await feedbackWith('all');
    for (final session in await steps.claudeSessions()) {
      if (!session.isFinishedWithItsWork(all)) continue;
      try {
        final DateTime? quietSince = await steps.lastConversationAt(session);
        if (quietSince == null ||
            passAt.difference(quietSince) < _stopsAfterQuiet) {
          continue;
        }
        await steps.stopSession(session.id);
        log('Stopped finished session ${session.id} (${session.name})');
      } on Exception catch (error) {
        log('Could not stop ${session.id}: $error');
      }
    }
  }

  /// Settles what is under way, then finds a session for what comes next. Null
  /// when nothing can start.
  Future<StartedWork?> startNext({DateTime? now}) async {
    final DateTime passAt = now ?? DateTime.now();
    final List<ServedFeedback> all = await feedbackWith('all');
    await _removeSupersededSessions(all);
    final List<ServedFeedback> open = [
      for (final item in all)
        if (!item.isResolved) item,
    ];
    await _settle(open, passAt);
    final Object? served = (await feedbackService.get('/next'))['feedback'];
    if (served == null) return null;
    final next = ServedFeedback(served as Map<String, dynamic>);
    try {
      final StartedWork? joined = await _joinSessionAtWork(next);
      if (joined != null) return joined;
    } on Exception catch (error) {
      // A session of its own is always right, only dearer.
      log('Could not give ${next.id} to a session at work: $error');
    }
    final String? holdReason = await steps.reasonNotToStart({
      for (final item in open) item.claudeSession,
    }, isAnswer: next.answeredReview != null);
    if (holdReason != null) {
      log(
        '${DateTime.now().toUtc().toIso8601String()} ${next.id} waits: $holdReason',
      );
      return null;
    }
    final ClaudeSession? asker = await steps.sessionToContinue(next, passAt);
    if (asker != null && await _continueSession(next, asker)) {
      return StartedWork(
        feedbackId: next.id,
        claudeSession: asker.id,
        isContinued: true,
      );
    }
    final (:claudeSession, :isIsolated) = await steps.startSession(next);
    await _tell(next, 'start', {
      'claudeSession': ?claudeSession,
      'isIsolated': isIsolated,
    });
    return StartedWork(feedbackId: next.id, claudeSession: claudeSession);
  }

  Future<void> _settle(List<ServedFeedback> open, DateTime now) async {
    // Items that share a session are interrupted by one stop and continue.
    final Set<String?> interrupted = {};
    for (final feedback in open) {
      if (feedback.isStopRequested) {
        await _stopAsAsked(feedback);
      } else if (interrupted.contains(feedback.claudeSession)) {
        continue;
      } else if (feedback.isInterruptDue) {
        interrupted.add(feedback.claudeSession);
        await _interruptForFollowUp(feedback, [
          for (final item in open)
            if (item.claudeSession == feedback.claudeSession) item,
        ]);
      } else {
        try {
          await _reportSilentSession(feedback, now);
        } on Exception catch (error) {
          log('Could not settle ${feedback.id}: $error');
        }
      }
    }
  }

  /// Tells the service what a session cannot say itself: that it ended before
  /// it did anything, waits at a prompt only the user can answer, or was cut off.
  Future<void> _reportSilentSession(
    ServedFeedback feedback,
    DateTime now,
  ) async {
    final String? claudeSession = feedback.claudeSession;
    final DateTime? startedAt = feedback.sessionStartedAt;
    if (feedback.json['status'] != 'working' ||
        claudeSession == null ||
        startedAt == null) {
      return;
    }
    if (feedback.isNewToSession) {
      final Duration unreadFor = now.difference(startedAt);
      if (unreadFor < _wakesWithin) return;
      final bool isAtWork =
          (await _sessionWith(claudeSession))?.state == 'working';
      if (!isAtWork || unreadFor > _readsWithin) {
        await _tell(feedback, 'hand-back');
      }
      return;
    }
    final Map<String, dynamic>? progress = feedback.progress;
    final bool hasBegun = progress != null && progress['step'] != stuckStep;
    final DateTime quietSince = hasBegun
        ? DateTime.parse(progress['updatedAt'] as String)
        : startedAt;
    if (now.difference(quietSince) <
        (hasBegun ? _reportsEndWithin : _beginsWithin)) {
      return;
    }
    if (!hasBegun && feedback.isContinued) {
      // Over for certain before a new session gets the answer, so that only one
      // acts on it.
      await steps.stopSession(claudeSession);
      await _tell(feedback, 'never-began');
      return;
    }
    final ClaudeSession? session = await _sessionWith(claudeSession);
    final bool isOver = session?.isOver ?? true;
    if (isOver && !hasBegun) {
      await _tell(feedback, 'never-began');
    } else if (isOver) {
      await _tell(feedback, 'progress', {
        'step': 'Its session ended without finishing',
        'hasStopped': true,
      });
    } else if (session!.state == 'blocked' && progress == null) {
      await _tell(feedback, 'progress', {
        'step': stuckStep,
        'note':
            'Claude Code asks something before this session can begin. Run this in a terminal on the Mac and answer it: claude attach ${session.id}',
      });
    }
  }

  /// Stops the session the user asked to have stopped, and tells the service
  /// once it is over. One that would not stop is tried again on the next pass. A
  /// session that has yet to read the item is at work on something else, and
  /// goes on.
  Future<void> _stopAsAsked(ServedFeedback feedback) async {
    if (feedback.isNewToSession) return _tell(feedback, 'hand-back');
    final String claudeSession = feedback.claudeSession!;
    // Refuses a session that is over already, which is as good.
    try {
      await steps.stopSession(claudeSession);
    } on Exception catch (error) {
      log('Could not stop $claudeSession: $error');
    }
    if ((await _sessionWith(claudeSession))?.isOver ?? true) {
      await _tell(feedback, 'stopped');
    }
  }

  /// Cuts off what the session on [feedback] runs and continues that session, so
  /// it reads the follow-up at once and keeps everything it knows. A session
  /// that cannot be continued reads as stopped, and a new one then takes the
  /// items.
  Future<void> _interruptForFollowUp(
    ServedFeedback feedback,
    List<ServedFeedback> sharing,
  ) async {
    final String claudeSession = feedback.claudeSession!;
    try {
      await steps.stopSession(claudeSession);
    } on Exception catch (error) {
      log('Could not stop $claudeSession: $error');
    }
    final ClaudeSession? session = await _sessionWith(claudeSession);
    // Still going: tried again on the next pass.
    if (session != null && !session.isOver) return;
    try {
      if (session == null) {
        throw const FeedbackServiceFailure('Claude Code no longer lists it');
      }
      await steps.resumeSession(
        session,
        tellOfInterrupt(feedback, [
          for (final item in sharing)
            if (item.hasUnreadFollowUps) item.id,
        ]),
      );
    } on Exception catch (error) {
      log('Could not continue $claudeSession: $error');
      for (final item in sharing) {
        await _tell(item, 'progress', {
          'step': 'Interrupted, and its session could not be continued',
          'hasStopped': true,
        });
      }
    }
    await _tell(feedback, 'interrupted');
  }

  /// Takes off Claude Code's list the sessions that are done for good: each
  /// handed an item to the user for a review, and another session has since gone
  /// on with it. One still in the middle of a turn, or with another item open,
  /// stays, and so does the last one of an item: it may have handed over more
  /// than once, and goes on when the user answers.
  Future<void> _removeSupersededSessions(List<ServedFeedback> all) async {
    final Set<String?> stillNeeded = {
      for (final item in all)
        if (!item.isResolved) item.claudeSession,
    };
    final List<ClaudeSession> sessions = await steps.claudeSessions();
    final Set<String> superseded = {
      for (final feedback in all)
        for (final claudeSession in feedback.supersededSessions)
          if (claudeSession != sessions.latestOf(feedback)?.id) claudeSession,
    };
    for (final claudeSession in superseded) {
      if (stillNeeded.contains(claudeSession)) continue;
      final ClaudeSession? session = sessions.withId(claudeSession);
      if (session == null || session.state == 'working') continue;
      try {
        await steps.removeSession(claudeSession);
      } on Exception catch (error) {
        log('Could not remove $claudeSession: $error');
      }
    }
  }

  /// Has [session], which asked the review the user answered, go on with
  /// [feedback]. False when it could not; it is then stopped, and a new one can
  /// start.
  Future<bool> _continueSession(
    ServedFeedback feedback,
    ClaudeSession session,
  ) async {
    try {
      await steps.stopSession(session.id);
    } on Exception catch (error) {
      // It has not been told of the answer, so a new session does not compete
      // with it.
      log('Could not stop ${session.id} to continue it: $error');
      return false;
    }
    // Recorded before it is woken: should this pass end in between, the next
    // ones find a session that never began, and not an answer that two sessions
    // could take.
    await _tell(feedback, 'start', {
      'claudeSession': session.id,
      'isIsolated': session.isIsolated,
    });
    try {
      await steps.resumeSession(session, tellOfAnswer(feedback));
      return true;
    } on Exception catch (error) {
      log('Could not continue ${session.id}: $error');
      // It may have begun all the same.
      await steps.stopSession(session.id);
      await _tell(feedback, 'never-began');
      return false;
    }
  }

  /// Gives [next] to a session at work, or asks the user which takes it. Null
  /// when it is to have a session of its own.
  Future<StartedWork?> _joinSessionAtWork(ServedFeedback next) async {
    Future<List<JoinableSession>> sessionsToJoin() async => joinableSessions(
      await feedbackWith('open'),
      (claudeSession) async =>
          (await _sessionWith(claudeSession))?.state == 'working',
    );
    Future<StartedWork> join(JoinableSession session, String reason) async {
      await steps.shareCopy(next, session.items.first);
      await _tell(next, 'start', {
        'claudeSession': session.claudeSession,
        'isIsolated': true,
        'hasJoined': true,
        'joinReason': reason,
      });
      return StartedWork(
        feedbackId: next.id,
        claudeSession: session.claudeSession,
        reason: reason,
      );
    }

    // Asked about already, so what was picked holds, if that session can still
    // take it.
    if (next.route?['claudeSession'] case final String picked) {
      final JoinableSession? session = (await sessionsToJoin())
          .where((each) => each.claudeSession == picked)
          .firstOrNull;
      if (session != null) return join(session, 'You picked it.');
      await _tell(next, 'conversation', {
        'from': 'claude',
        'text': 'The session you picked could no longer take it, so it gets one of its own.',
      });
    } else if (next.route == null && next.canJoin) {
      final List<JoinableSession> joinable = await sessionsToJoin();
      if (joinable.isEmpty) return null;
      final Route route = await steps.chooseSession(next, joinable);
      if (route.session case final JoinableSession session) {
        return join(session, route.reason!);
      }
      if (route.doubt case final Map<String, Object> doubt) {
        await _tell(next, 'route-question', doubt);
        return StartedWork(feedbackId: next.id, isAsked: true);
      }
    }
    return null;
  }
}
