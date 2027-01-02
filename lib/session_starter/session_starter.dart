import 'package:collection/collection.dart';

import '../session_bays/bay_hold.dart';
import '../session_bays/session_bays.dart';
import '../feedback/feedback_status.dart';
import '../feedback_service/campaign.dart';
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

  /// Why the factory lets no session start or go on now, however many work, or
  /// null.
  Future<String?> holdReason();

  /// The bays kept from new work while the factory ships.
  Future<List<BayHold>> bayHolds();

  /// Why Claude's own limits leave no room for a campaign's updates now, or
  /// null. `SessionStarter` asks about the bays itself.
  Future<String?> campaignHoldReason();

  /// The commit that each repo is at, by its name.
  Future<Map<String, String>> repoHeads();
}

/// What one start came to. With [isAsked] the user was asked which session
/// takes it; [reason] is set when a session already at work took it.
class const StartedWork({
  required final String feedbackId,
  final String? claudeSession,
  final String? reason,
  final bool isContinued = false,
  final bool isAsked = false,
  final bool isResumedAfterBump = false,
}) {
  String get logLine {
    if (isAsked) return 'asked which session takes $feedbackId';
    if (isResumedAfterBump) {
      return 'resumed session $claudeSession on $feedbackId';
    }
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

  /// The bays as the service has them, and with them each session that Claude Code
  /// has in the middle of a turn on an item [open], though the service takes it to
  /// wait or to have stopped: what it reported has not arrived.
  Future<SessionBays> _baysOf(
    List<ServedFeedback> open, {
    List<BayHold> holds = const [],
  }) async {
    final List<ClaudeSession> sessions = await steps.claudeSessions();
    return SessionBays(
      heldForItems: open.map((item) => item.bayHolder).nonNulls,
      holds: holds,
    ).alsoHeldBy({
      for (final item in open)
        if (!item.isShipped &&
            (sessions.withId(item.claudeSession)?.isInATurn ?? false))
          item.claudeSession!,
    });
  }

  /// Why [next] can neither start nor go on now, or null.
  Future<String?> _reasonNotToStart(
    ServedFeedback next,
    List<ServedFeedback> open,
  ) async {
    final SessionBays bays = await _baysOf(open, holds: await steps.bayHolds());
    return bays.reasonNoneIsOpen(isUrgent: next.isUrgent) ??
        await steps.holdReason();
  }

  /// Why no campaign update may start now, urgent or not, or null: they have the
  /// Mac only while nothing else is at work, and leave Claude's limits some room.
  Future<String?> _reasonNoUpdateMayStart(List<ServedFeedback> open) async =>
      (await _baysOf(open, holds: await steps.bayHolds())).reasonNotAllEmpty ??
      await steps.campaignHoldReason();

  /// Stops sessions on other than urgent work until [urgent] has a bay, the
  /// least far along first: fewest steps of its plan done, and one that ships
  /// after all that do not. None is stopped when that would not free a bay, or
  /// while the factory holds new work.
  Future<void> _makeRoomFor(
    ServedFeedback urgent,
    List<ServedFeedback> open,
  ) async {
    if (await steps.holdReason() != null) return;
    final SessionBays bays = await _baysOf(open);
    if (bays.tooManyForOneMore == 0) return;
    final List<ClaudeSession> sessions = await steps.claudeSessions();
    final List<_BumpCandidate> candidates = [];
    for (final holder in bays.holders) {
      final ClaudeSession? session = sessions.withId(holder.claudeSession);
      final List<ServedFeedback> its = [
        for (final item in open)
          if (item.claudeSession == holder.claudeSession) item,
      ];
      final bool isUrgentWork = open.any(
        (item) =>
            item.isUrgent &&
            (item.claudeSession == holder.claudeSession ||
                its.any((mine) => mine.id == item.jointWithId)),
      );
      if (session == null ||
          isUrgentWork ||
          its.any((item) => item.bayHolder == null || item.isStopRequested)) {
        continue;
      }
      candidates.add(_BumpCandidate(session, its));
    }
    if (candidates.length < bays.tooManyForOneMore) return;
    candidates.sort();
    for (final candidate in candidates.take(bays.tooManyForOneMore)) {
      await _bump(candidate, forId: urgent.id);
    }
  }

  Future<void> _bump(_BumpCandidate bumped, {required String forId}) async {
    final String claudeSession = bumped.session.id;
    // Recorded first: a session stopped with its items still reading as at work
    // would be taken to have ended without finishing.
    for (final item in bumped.items) {
      await _tell(item, 'bump', {'forId': forId});
    }
    try {
      await steps.stopSession(claudeSession);
      log('Stopped session $claudeSession to make room for urgent $forId');
    } on Exception catch (error) {
      log('Could not stop $claudeSession for urgent $forId: $error');
      for (final item in bumped.items) {
        if (!item.isNewToSession) await _tell(item, 'resume-bumped');
      }
    }
  }

  /// Has the session that was stopped for an urgent item go on with all it had,
  /// [next] among them.
  Future<StartedWork?> _resumeBumped(
    ServedFeedback next,
    List<ServedFeedback> open,
  ) async {
    final String claudeSession = next.bumpedSession!;
    final List<ServedFeedback> its = [
      for (final item in open)
        if (item.bumpedSession == claudeSession &&
            item.status == FeedbackStatus.waiting)
          item,
    ];
    // Recorded before it is woken, as in _continueSession.
    for (final item in its) {
      await _tell(item, 'resume-bumped');
    }
    try {
      final ClaudeSession? session = await _sessionWith(claudeSession);
      if (session == null) {
        throw const FeedbackServiceFailure('Claude Code no longer lists it');
      }
      await steps.stopSession(claudeSession);
      await steps.resumeSession(
        session,
        tellOfResume(next, [for (final item in its) item.id]),
      );
    } on Exception catch (error) {
      log('Could not continue $claudeSession: $error');
      for (final item in its) {
        await _tell(item, 'progress', {
          'step': 'Stopped for an urgent item, and its session could not be continued',
          'hasStopped': true,
        });
      }
    }
    return StartedWork(
      feedbackId: next.id,
      claudeSession: claudeSession,
      isContinued: true,
      isResumedAfterBump: true,
    );
  }

  /// Gives the session that asked on [next] a bay, so that the hook waiting in it
  /// gets the user's answer. With no process left to wait, it is brought here.
  Future<StartedWork?> _giveBayToGoOn(ServedFeedback next) async {
    final ClaudeSession? asker = await _sessionWith(next.claudeSession ?? '');
    if (asker == null || (asker.isOver && asker.pid == null)) {
      return _bringAnswer(next);
    }
    try {
      await _tell(next, 'give-bay');
    } on FeedbackServiceFailure catch (failure) {
      // Answered in the session meanwhile.
      if (failure.statusCode == 409) return null;
      // A service from before this could be said, which waited for the hook
      // before it had this answer brought.
      if (failure.statusCode == 404) return _bringAnswer(next);
      rethrow;
    }
    return StartedWork(
      feedbackId: next.id,
      claudeSession: asker.id,
      isContinued: true,
    );
  }

  /// Has the session that asked on [next] go on with the user's answer, whatever
  /// has become of its hook and its process, or a new one when Claude Code no
  /// longer has it. Null when the hook took the answer there after all, or the
  /// session would not stop: two must not work in one copy of the code.
  Future<StartedWork?> _bringAnswer(ServedFeedback next) async {
    final ClaudeSession? asker = next.claudeSession == null
        ? null
        : await _sessionWith(next.claudeSession!);
    if (asker?.sessionId != null) {
      // Recorded before it is stopped, as the hook can no longer take it then.
      try {
        await _tell(next, 'resume-answered');
      } on FeedbackServiceFailure catch (failure) {
        if (failure.statusCode != 409) rethrow;
        return null;
      }
      try {
        await steps.stopSession(asker!.id);
      } on Exception catch (error) {
        log('Could not stop ${asker!.id} to bring it the answer: $error');
        await _tell(next, 'progress', {
          'step': 'You answered, and its session could not be continued',
          'hasStopped': true,
        });
        return null;
      }
      try {
        await steps.resumeSession(asker, tellOfAnsweredQuestion(next));
        return StartedWork(
          feedbackId: next.id,
          claudeSession: asker.id,
          isContinued: true,
        );
      } on Exception catch (error) {
        log('Could not continue ${asker.id}: $error');
        // It may have begun all the same.
        await steps.stopSession(asker.id);
        await _tell(next, 'never-began');
      }
    }
    return StartedWork(
      feedbackId: next.id,
      claudeSession: await _startSession(next),
    );
  }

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

  /// Files the updates of every campaign whose time has come. They are due in
  /// this Mac's time, and say at which commit each repo is. One that fails
  /// keeps no feedback from its session, and is tried again the next pass.
  Future<void> _runDueCampaigns(DateTime passAt) async {
    try {
      final Map<String, dynamic> served = await feedbackService.get(
        '/campaigns',
      );
      final List<String> knownRepos = (served['repos'] as List<dynamic>)
          .cast<String>();
      final Map<Campaign, DateTime> dueAtByCampaign = {
        for (final campaign in served['campaigns'] as List<dynamic>)
          if (Campaign.fromJson(campaign as Map<String, dynamic>)
              case final Campaign due when due.dueRun(passAt) != null)
            due: due.dueRun(passAt)!,
      };
      final Map<String, String> heads = await steps.repoHeads();
      if (!const SetEquality<String>().equals(
        knownRepos.toSet(),
        heads.keys.toSet(),
      )) {
        await feedbackService.put('/campaigns/repos', {
          'repos': heads.keys.toList(),
        });
      }
      for (final MapEntry(key: campaign, value: dueAt)
          in dueAtByCampaign.entries) {
        await feedbackService.post('/campaigns/${campaign.id}/run', {
          'dueAt': dueAt.toUtc().toIso8601String(),
          'heads': heads,
        });
        log('Ran the campaign ${campaign.name}');
      }
    } on Exception catch (error) {
      log('Could not run the campaigns: $error');
    }
  }

  /// Settles what is under way, then finds a session for what comes next. Null
  /// when nothing can start.
  Future<StartedWork?> startNext({DateTime? now}) async {
    final DateTime passAt = now ?? DateTime.now();
    await _runDueCampaigns(passAt);
    final List<ServedFeedback> all = await feedbackWith('all');
    await _removeSupersededSessions(all);
    final List<ServedFeedback> open = [
      for (final item in all)
        if (!item.isResolved) item,
    ];
    await _settle(open, passAt);
    // Read only while one waits: unless it is said here, none starts.
    if (open.any(
      (item) => item.isCampaignUpdate && item.status == FeedbackStatus.waiting,
    )) {
      await feedbackService.put('/campaigns/clearance', {
        'reason': await _reasonNoUpdateMayStart(await feedbackWith('open')),
      });
    }
    final Object? served = (await feedbackService.get('/next'))['feedback'];
    if (served == null) return null;
    final next = ServedFeedback(served as Map<String, dynamic>);
    // A bay may have filled since updates were cleared. Asked before anything is
    // stopped to make room, which an update never is a reason for.
    if (next.isUpdateYetToBegin) {
      final String? updateHold = await _reasonNoUpdateMayStart(
        await feedbackWith('open'),
      );
      if (updateHold != null) {
        log('${next.id} waits: $updateHold');
        return null;
      }
    }
    // An urgent item gets a session of its own, and one that was stopped or
    // answered goes back to its own.
    if (!next.isUrgent && next.bumpedSession == null && !next.isAnswerDue) {
      try {
        final StartedWork? joined = await _joinSessionAtWork(next);
        if (joined != null) return joined;
      } on Exception catch (error) {
        // A session of its own is always right, only dearer.
        log('Could not give ${next.id} to a session at work: $error');
      }
    }
    if (next.isUrgent) await _makeRoomFor(next, await feedbackWith('open'));
    // As they stand now, not as before what was just settled or stopped.
    final List<ServedFeedback> atWork = await feedbackWith('open');
    final String? holdReason = await _reasonNotToStart(next, atWork);
    if (holdReason != null) {
      log(
        '${DateTime.now().toUtc().toIso8601String()} ${next.id} waits: $holdReason',
      );
      return null;
    }
    if (next.bumpedSession != null) return _resumeBumped(next, atWork);
    if (next.isAnswerDue) return _giveBayToGoOn(next);
    final ClaudeSession? asker = await steps.sessionToContinue(next, passAt);
    if (asker != null && await _continueSession(next, asker)) {
      return StartedWork(
        feedbackId: next.id,
        claudeSession: asker.id,
        isContinued: true,
      );
    }
    final String? claudeSession = await _startSession(next);
    return StartedWork(feedbackId: next.id, claudeSession: claudeSession);
  }

  /// Starts a session of its own on [feedback]. The service hears of it before:
  /// the session can read the item before its id is known here, and what it has
  /// read must not change.
  Future<String?> _startSession(ServedFeedback feedback) async {
    try {
      await _tell(feedback, 'starting');
    } on FeedbackServiceFailure catch (failure) {
      // A service from before this could be said. This program is replaced as
      // soon as its code lands, the service only once it is deployed.
      if (failure.statusCode != 404) rethrow;
    }
    final ({String? claudeSession, bool isIsolated}) started;
    try {
      started = await steps.startSession(feedback);
    } on Exception {
      // One that did start, though it was not heard from, stays announced: the
      // next pass finds and records it.
      final bool isRunning = (await steps.claudeSessions()).any(
        (session) => session.name == feedback.sessionName && !session.isOver,
      );
      if (!isRunning) await _tell(feedback, 'never-began');
      rethrow;
    }
    await _tell(feedback, 'start', {
      'claudeSession': ?started.claudeSession,
      'isIsolated': started.isIsolated,
    });
    return started.claudeSession;
  }

  Future<void> _settle(List<ServedFeedback> open, DateTime now) async {
    // Items that share a session are interrupted by one stop and continue.
    final Set<String?> interrupted = {};
    // One that waits for the user's answer has not ended without finishing, also
    // for its other items. A follow-up it cannot read needs a session now.
    final Set<String?> asking = {
      for (final item in open)
        if (item.isAskingUser && !item.hasUnreadFollowUps) item.claudeSession,
    };
    for (final feedback in open) {
      if (feedback.isStopRequested) {
        await _stopAsAsked(feedback);
      } else if (interrupted.contains(feedback.claudeSession)) {
        continue;
      } else if (feedback.isInterruptDue) {
        // One that waits for the user's answer has no bay to go on in.
        if (feedback.bayHolder == null &&
            await _reasonNotToStart(feedback, await feedbackWith('open')) !=
                null) {
          continue;
        }
        interrupted.add(feedback.claudeSession);
        await _interruptForFollowUp(feedback, [
          for (final item in open)
            if (item.claudeSession == feedback.claudeSession) item,
        ]);
      } else if (feedback.isAnswerDue &&
          feedback.status == FeedbackStatus.working) {
        // It was given its bay, and no hook has come for the answer.
        try {
          await _bringAnswer(feedback);
        } on Exception catch (error) {
          log('Could not bring the answer to ${feedback.id}: $error');
        }
      } else if (!asking.contains(feedback.claudeSession)) {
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
        if (!item.isResolved) ...[item.claudeSession, item.bumpedSession],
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

/// A session that an urgent item may have stopped. The first to be stopped
/// sorts first.
class const _BumpCandidate(
  final ClaudeSession session,
  final List<ServedFeedback> items,
) implements Comparable<_BumpCandidate> {
  /// Whether it ships now, which is nearly done.
  bool get _isShipping {
    final Map<String, dynamic>? latest = maxBy([
      for (final item in items) ?item.progress,
    ], (progress) => progress['updatedAt'] as String? ?? '');
    final Object? activity =
        (latest?['spans'] as List<dynamic>?)?.lastOrNull is Map
        ? ((latest!['spans'] as List<dynamic>).last as Map)['activity']
        : null;
    return activity == 'shipping';
  }

  int get _doneStepCount => [
    for (final item in items)
      for (final step
          in item.progress?['plan'] as List<dynamic>? ?? const <dynamic>[])
        if ((step as Map)['doneAt'] != null) step,
  ].length;

  @override
  int compareTo(_BumpCandidate other) {
    if (_isShipping != other._isShipping) return _isShipping ? 1 : -1;
    final int byDone = _doneStepCount.compareTo(other._doneStepCount);
    // Of two as far along, the later one has spent less.
    return byDone != 0
        ? byDone
        : (other.session.startedAt ?? 0).compareTo(session.startedAt ?? 0);
  }
}
