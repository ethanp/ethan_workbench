import 'package:collection/collection.dart';

import '../../feedback/design_first_step.dart';
import '../../feedback/feedback_status.dart';
import '../../feedback/update_turn.dart';
import '../../session_bays/answer_wait.dart';
import '../session_contract.dart';
import 'feedback_bays.dart';
import 'session_progress_record.dart';
import 'stored_feedback.dart';
import 'stored_json.dart';

/// Where a piece of feedback stands. This is the only place that decides it: the
/// service serves the answer, and the session starter and the apps read it.
extension FeedbackStanding on StoredFeedback {
  /// A session told of a follow-up as it stops has reported going on by then.
  static const _goesOnWithin = Duration(minutes: 2);

  /// A session silent for longer than this no longer keeps others from starting.
  static const _holdsQueueFor = Duration(hours: 2);

  /// Long enough to tap an answer, short enough that an item never sits.
  static const answersRoutingWithin = Duration(minutes: 2);

  /// More would fail the same way, again and again, with nobody told.
  static const _maxFalseStarts = 3;

  /// The designs last handed over: a pick among them holds through later rounds.
  Map<String, dynamic>? get designReview =>
      allReviews.lastWhereOrNull((review) => review['kind'] == 'design');

  /// What was last built and handed over in this round, unless designs were
  /// drawn since.
  Map<String, dynamic>? get buildReview {
    final Map<String, dynamic>? review = currentRound.reviews.lastOrNull;
    return review?['kind'] == 'build' ? review : null;
  }

  /// Where design-first feedback is, or null for any other. `design`, `build`
  /// and `ship` are a session's to do; `pick` and `review` wait for the user.
  /// Most builds go from `build` to `ship` without a `review`.
  DesignFirstStep? get designFirstStep {
    if (!isDesignFirst) return null;
    final Map<String, dynamic>? result = currentRound.result;
    if (currentRound.shipment != null ||
        (result != null && result['isDropped'] != true)) {
      return DesignFirstStep.ship;
    }
    final Map<String, dynamic>? built = buildReview;
    if (built != null) {
      if (built['answeredAt'] == null) return DesignFirstStep.review;
      return built['answer'] == shipItAnswer
          ? DesignFirstStep.ship
          : DesignFirstStep.build;
    }
    final Map<String, dynamic>? drawn = designReview;
    if (drawn == null) return DesignFirstStep.design;
    return drawn['answeredAt'] != null
        ? DesignFirstStep.build
        : DesignFirstStep.pick;
  }

  /// The user chose one of the designs last drawn, as it is.
  bool get _isPickedAsDrawn {
    final Map<String, dynamic>? drawn = designReview;
    return drawn != null &&
        drawn
            .objects('options')
            .any((option) => option['label'] == drawn['answer']);
  }

  /// Whether the user wrote [quote], in a follow-up of this round or as their
  /// answer to the designs last drawn.
  bool isInWordsOfUser(String quote) =>
      conversation.isQuotedInFollowUpOfThisRound(quote) ||
      (quote.trim().isNotEmpty &&
          (designReview?.text('answer')?.contains(quote.trim()) ?? false));

  /// Why the user has not approved what a session would ship; null when they
  /// have, or need not. A design picked as drawn approves its build, and so
  /// does an answer about the build. Whether an answer in words settles the
  /// design is the session's to judge, so it has to say so: [isQuotingUser] is
  /// whether it gave words that pass [isInWordsOfUser].
  String? reasonNotApproved({required bool isQuotingUser}) {
    // No words stand in for the answer: a follow-up would have been it.
    if (openReview != null) return 'It waits for the user to answer a review';
    if (!isDesignFirst || isQuotingUser || buildReview != null) return null;
    if (designReview == null) {
      return 'The user has not picked a design yet. Ask with review_designs first';
    }
    return _isPickedAsDrawn
        ? null
        : 'The user picked none of the designs as drawn. If their answer '
              'settles the design, quote the words that do as preApprovalQuote. '
              'If it does not, call review_designs again';
  }

  /// The review the user has yet to answer, or null.
  Map<String, dynamic>? get openReview {
    final Map<String, dynamic>? review = buildReview ?? designReview;
    return isResolved || review == null || review['answeredAt'] != null
        ? null
        : review;
  }

  /// The routing question the user can still answer, or null.
  Map<String, dynamic>? openRouting(DateTime now) {
    final Map<String, dynamic>? routing = currentRound.routing;
    final bool isOpen =
        routing != null &&
        routing['answeredAt'] == null &&
        !isResolved &&
        // An urgent item gets a session of its own without asking.
        !isUrgent &&
        currentRound.blockers.isEmpty &&
        currentRound.sessions.isEmpty &&
        !isFollowedUpByUser &&
        now.difference(DateTime.parse(routing.text('askedAt')!)) <
            answersRoutingWithin;
    return isOpen ? routing : null;
  }

  /// For feedback that was asked about and no longer is, `{ claudeSession? }`:
  /// the session the user picked, or none for one of its own. Else null.
  Map<String, dynamic>? _settledRoute(DateTime now) {
    final Map<String, dynamic>? routing = currentRound.routing;
    if (routing == null || openRouting(now) != null) return null;
    final Map<String, dynamic>? picked = isFollowedUpByUser
        ? null
        : routing
              .objects('options')
              .firstWhereOrNull(
                (option) => option['label'] == routing['answer'],
              );
    return {'claudeSession': ?picked?['claudeSession']};
  }

  /// It waits for its first session or for other items, and none is about to
  /// start: what it says can still change, since whoever takes it reads it
  /// afterwards. This alone decides whether its message can be edited.
  bool isUnstartedAt(DateTime now) =>
      const [
        FeedbackStatus.waiting,
        FeedbackStatus.blocked,
      ].contains(statusAt(now)) &&
      rounds.length == 1 &&
      currentRound.startingAt == null &&
      currentRound.joint == null &&
      currentRound.shipment == null &&
      currentRound.reviews.isEmpty &&
      currentRound.sessions.every((session) => session.leftNothingBegun);

  /// Why its message can no longer be edited; null while [isUnstartedAt].
  String? reasonNotEditableAt(DateTime now) {
    if (isUnstartedAt(now)) return null;
    if (isResolved) return 'It is resolved';
    if (currentRound.shipment != null) return 'It has shipped';
    if (openReview != null) return 'It waits for the user to answer a review';
    if (currentRound.joint?['withId'] case final Object withId) {
      return 'The session on $withId does this one too';
    }
    if (statusAt(now) == FeedbackStatus.stopped) return 'It is stopped';
    if (openSession != null) return 'A session has it';
    if (currentRound.startingAt != null) return 'A session is starting on it';
    return 'A session has worked from what it said';
  }

  /// waiting   for a session to start on it
  /// blocked   on other items, until all are resolved. Items held up only
  ///           by the queue are served as blocked too, but stand here as waiting
  /// working   a session is on it, or the factory is finishing what one shipped
  /// stopped   its session ended without finishing, or the user stopped it or
  ///           took it back, and only the user can say how to go on
  /// review    the user has a design to pick or a question on a build
  /// resolved
  FeedbackStatus statusAt(DateTime now) {
    final List<FeedbackSession> sessions = currentRound.sessions;
    if (isResolved) return FeedbackStatus.resolved;
    if (currentRound.blockers.isNotEmpty) return FeedbackStatus.blocked;
    if (openReview != null) return FeedbackStatus.review;
    // Also with an unread follow-up: the factory sends it back when it gets
    // there.
    if (currentRound.shipment != null) return FeedbackStatus.working;
    // Never stopped or waiting itself: where the work stands is the other's to
    // say.
    if (currentRound.joint != null) return FeedbackStatus.working;
    final FeedbackSession? session = sessions.lastOrNull;
    if (session == null) return FeedbackStatus.waiting;
    bool wroteSince(String time) =>
        unreadFollowUpsIn(json)
            .any((followUp) => followUp.text('at')!.compareTo(time) > 0);
    if (const ['stoppedByUser', 'takenBack'].contains(session.end)) {
      // By when it was written, not whether it was read: the dying session may
      // have.
      final String? stopAskedAt = session.stopRequestedAt;
      final bool followedUp =
          stopAskedAt != null &&
          conversation.messages.any(
            (message) =>
                message['kind'] == 'followUp' &&
                message.text('at')!.compareTo(stopAskedAt) > 0,
          );
      return followedUp ? FeedbackStatus.waiting : FeedbackStatus.stopped;
    }
    if (session.end != null) {
      final int falseStarts = sessions
          .skip(
            sessions.length > _maxFalseStarts
                ? sessions.length - _maxFalseStarts
                : 0,
          )
          .where((earlier) => earlier.end == 'neverBegan')
          .length;
      return falseStarts == _maxFalseStarts && !wroteSince(session.startedAt)
          ? FeedbackStatus.stopped
          : FeedbackStatus.waiting;
    }
    // Answered, it is in line for a bay, and at work from when it has one. Its
    // turn may have ended on the question.
    if (unsettledQuestion case final question? when !question.isOpen) {
      return question.isHeldForBay
          ? FeedbackStatus.waiting
          : FeedbackStatus.working;
    }
    final String? stoppedAt = session.stoppedAt;
    if (stoppedAt == null) return FeedbackStatus.working;
    // Its own session is told first. One that does not go on will not be.
    final bool isIdle =
        now.difference(DateTime.parse(stoppedAt)) > _goesOnWithin;
    return isIdle && unreadFollowUpsIn(json).isNotEmpty
        ? FeedbackStatus.waiting
        : FeedbackStatus.stopped;
  }

  /// Whether the session has its change made and is committing, shipping and
  /// confirming it: it has run a command that ships since it last changed code.
  /// What it reads or runs after that, such as checking the deploys, is part of
  /// it.
  static bool _isShipping(FeedbackSession session) =>
      session.progress
          ?.objects('spans')
          .lastWhereOrNull(
            (span) => const ['changing', 'shipping'].contains(span['activity']),
          )?['activity'] ==
      'shipping';

  /// Whether a session that the starter began is on it and has more to do, now or
  /// once the user has answered it or a bay is open. Its copy of the code is in
  /// use, and it can be stopped. Whether it holds a bay is another question, which
  /// [FeedbackBays] answers.
  bool hasSessionUnderWay(DateTime now) =>
      openSession?.claudeSession != null &&
      (statusAt(now) == FeedbackStatus.working ||
          sessionWait == AnswerWait.bay);

  /// Whether what the session on it runs may be cut off for a follow-up. Not
  /// while it ships, which would leave a push or an install half done, not before
  /// it has read this item, when what runs is for another one, and not while it
  /// waits for a bay, when nothing runs.
  bool canInterrupt(DateTime now) {
    if (!hasSessionUnderWay(now) || sessionWait == AnswerWait.bay) return false;
    final FeedbackSession session = openSession!;
    return !session.isUnread &&
        session.stopRequestedAt == null &&
        session.progress?.objects('spans').lastOrNull?['activity'] !=
            'shipping';
  }

  /// When the user last answered what it asked in this round, its session's
  /// question or a review; null when nothing was answered.
  String? get lastAnsweredAt => [
    ?unsettledQuestion?.answeredAt,
    for (final review in currentRound.reviews) ?review.text('answeredAt'),
  ].maxOrNull;

  /// Whether the session it waits for would begin a campaign update, which has to
  /// wait until one may start. One that was answered or stopped for an urgent
  /// item only goes on.
  bool get isUpdateYetToBegin =>
      isCampaignUpdate && lastAnsweredAt == null && bumpedSession == null;

  /// Whether the next session on it starts from the review the user answered.
  bool goesOnFromAnsweredReview(DateTime now) =>
      statusAt(now) == FeedbackStatus.waiting &&
      openSession == null &&
      currentRound.reviews.lastOrNull?['answeredAt'] != null &&
      const [
        'handedOver',
        'neverBegan',
      ].contains(currentRound.sessions.lastOrNull?.end);

  /// Whether what was built waits for the user to look at it before it ships.
  bool get isAwaitingBuildReview =>
      designFirstStep == DesignFirstStep.review && !isResolved;

  /// Whether no session may start while this one stands as it does. A session
  /// with a copy of the code of its own never holds others up. One without
  /// leaves its work in the shared checkout, where another would build on it and
  /// ship it.
  bool holdsQueue(DateTime now) {
    final FeedbackSession? session = currentRound.sessions.lastOrNull;
    if (session == null || session.isIsolated) return false;
    if (isAwaitingBuildReview) return true;
    // One the user stopped left its work there too.
    final bool hasLeftWork =
        session.end == null || session.end == 'stoppedByUser';
    if (!const [
          FeedbackStatus.working,
          FeedbackStatus.stopped,
        ].contains(statusAt(now)) ||
        !hasLeftWork) {
      return false;
    }
    return now.difference(
          DateTime.parse(
            session.progress?.text('updatedAt') ?? session.startedAt,
          ),
        ) <
        _holdsQueueFor;
  }

  /// For feedback given to a session already at work, `{ id, isUnread, reason?
  /// }`: the item of [all] that the same session is on, whether it has yet to
  /// read this one, and why it went there. Of several, one it has not finished
  /// with, the one it last reported on.
  Map<String, dynamic>? _sharedSession(List<StoredFeedback> all) {
    final FeedbackSession? session = openSession;
    if (session == null || !session.hasJoined) return null;
    final List<_TurnOnAnother> others = [];
    for (final other in all.where((other) => other.id != id)) {
      final FeedbackSession? ownTurn = other.sessionsOfAllRounds
          .toList()
          .lastWhereOrNull(
            (turn) =>
                turn.claudeSession == session.claudeSession &&
                !turn.isUnread &&
                !const [
                  'handedBack',
                  'neverBegan',
                  'replaced',
                ].contains(turn.end),
          );
      if (ownTurn == null) continue;
      others.add(
        _TurnOnAnother(
          feedbackId: other.id,
          isOpen: ownTurn.end == null,
          reportedAt: ownTurn.progress?.text('updatedAt') ?? ownTurn.startedAt,
        ),
      );
    }
    mergeSort(
      others,
      compare: (a, b) => a.isOpen != b.isOpen
          ? (a.isOpen ? -1 : 1)
          : b.reportedAt.compareTo(a.reportedAt),
    );
    if (others.isEmpty) return null;
    return {
      'id': others.first.feedbackId,
      'isUnread': session.isUnread,
      'reason': ?session.json['joinReason'],
    };
  }

  /// The session that last worked on it in its current or an earlier round.
  String? get _workedInSession => sessionsOfAllRounds
      .toList()
      .lastWhereOrNull((session) => session.claudeSession != null)
      ?.claudeSession;

  Map<String, dynamic>? get _claudeAppSession => sessionsOfAllRounds
      .toList()
      .lastWhereOrNull((session) => session.claudeAppSession != null)
      ?.claudeAppSession;

  /// The session whose progress is served with the item, when one's is.
  FeedbackSession? _sessionShownLive(FeedbackStatus status) {
    final FeedbackSession? session = openSession;
    if ((session?.isUnread ?? false) ||
        status == FeedbackStatus.working ||
        sessionWait == AnswerWait.bay) {
      return session;
    }
    if (status != FeedbackStatus.stopped) return null;
    final FeedbackSession? last = currentRound.sessions.lastOrNull;
    return session ?? (last?.end == 'stoppedByUser' ? last : null);
  }

  /// The sessions of every round that wrote a plan, said something or did
  /// something, oldest first, but for the one whose progress is served with the
  /// item. Together with that one they are the item's work record.
  List<FeedbackSession> pastSessions(FeedbackStatus status) {
    final FeedbackSession? shownLive = _sessionShownLive(status);
    return [
      for (final session in sessionsOfAllRounds)
        if (session.json != shownLive?.json &&
            ['plan', 'diary', 'spans'].any(
              (kept) => session.progress?.objects(kept).isNotEmpty ?? false,
            ))
          session,
    ];
  }

  /// The sessions that handed it to the user for a review, and that another has
  /// since taken over from.
  List<String> get _supersededSessions {
    final List<FeedbackSession> sessions = sessionsOfAllRounds.toList();
    return [
      for (final session in sessions.take(
        sessions.isEmpty ? 0 : sessions.length - 1,
      ))
        if (session.end == 'handedOver') ?session.claudeSession,
    ];
  }

  /// The session that asked the last review, while nothing has happened to the
  /// item's sessions since: one that was given up on is not offered again.
  String? get _reviewAskerSession {
    final FeedbackSession? last = currentRound.sessions.lastOrNull;
    return last?.end == 'handedOver' ? last!.claudeSession : null;
  }

  Map<String, dynamic>? get _servedShipment {
    final Map<String, dynamic>? shipment = currentRound.shipment;
    if (shipment == null) return null;
    return {
      for (final field in const [
        'id',
        'at',
        'apps',
        'resolution',
        'changeSummary',
        'landed',
      ])
        field: ?shipment[field],
    };
  }

  /// What the factory sent back, until a session takes it up or it ships again.
  Map<String, dynamic>? get _servedSentBack {
    final Map<String, dynamic>? sentBack = currentRound.sentBack;
    if (sentBack == null ||
        currentRound.shipment != null ||
        currentRound.result != null ||
        currentRound.sessions.any(
          (session) =>
              session.startedAt.compareTo(sentBack['at'] as String) > 0,
        )) {
      return null;
    }
    return {'cause': sentBack['cause'], 'reason': sentBack['reason']};
  }

  /// Whether it is blocked on [otherId], directly or through what it is blocked
  /// on.
  bool waitsOn(String otherId, List<StoredFeedback> all) =>
      currentRound.openBlockerIds.any(
        (blockerId) =>
            blockerId == otherId ||
            (all
                    .firstWhereOrNull((feedback) => feedback.id == blockerId)
                    ?.waitsOn(otherId, all) ??
                false),
      );

  /// The blocks someone recorded on it, as they are served, or null. `id` and
  /// `reason` are those of the first still open, which is all that an app
  /// installed before there could be several reads.
  Map<String, dynamic>? get _servedRecordedBlock {
    final List<StoredBlocker> blockers = currentRound.blockers;
    final StoredBlocker? firstOpen = blockers.firstWhereOrNull(
      (blocker) => blocker.isOpen,
    );
    if (firstOpen == null) return null;
    return {
      'id': firstOpen.onId,
      'reason': firstOpen.reason,
      'isAwaitingReview': false,
      'aheadCount': 0,
      'blockers': [
        for (final blocker in blockers)
          {
            'id': blocker.onId,
            'reason': blocker.reason,
            'isOpen': blocker.isOpen,
          },
      ],
    };
  }

  /// Why the factory is not getting on with the shipment, once it has failed
  /// often or long enough that waiting will not do: the user is shown this.
  Map<String, dynamic>? _stuckShipment(DateTime now) {
    if (currentRound.result != null) return null;
    final Map<String, dynamic>? stall = currentRound.shipment?.object('stall');
    if (stall == null) return null;
    final int count = stall['count'] as int;
    final bool isStuck =
        count >= 3 ||
        (count == 2 &&
            now.difference(DateTime.parse(stall.text('since')!)) >=
                const Duration(minutes: 10));
    return isStuck
        ? {'since': stall['since'], 'reason': stall['reason']}
        : null;
  }

  /// As it is served: what was sent and said, and where the current round
  /// stands. `status` is that of [statusAt], or `blocked` for what waits behind
  /// another item: [queueBlock] when the queue holds it up. [bays] is of every
  /// piece of feedback, which `sharedSession` is found in.
  Map<String, dynamic> served({
    required FeedbackBays bays,
    Map<String, dynamic>? queueBlock,
    int? queuePosition,
    UpdateTurn? updateTurn,
  }) {
    final DateTime now = bays.now;
    final List<StoredFeedback> all = bays.all;
    final Map<String, dynamic>? blockedOn = _servedRecordedBlock ?? queueBlock;
    final List<FeedbackSession> sessions = currentRound.sessions;
    final Map<String, dynamic>? result = currentRound.result;
    final Map<String, dynamic>? joint = currentRound.joint;
    final FeedbackStatus status = statusAt(now);
    final FeedbackSession? session = openSession;
    final FeedbackSession? stoppedByUser =
        status == FeedbackStatus.stopped && sessions.last.end == 'stoppedByUser'
        ? sessions.last
        : null;
    final FeedbackSession? takenBack =
        status == FeedbackStatus.stopped && sessions.last.end == 'takenBack'
        ? sessions.last
        : null;
    final FeedbackSession? shownLive = _sessionShownLive(status);
    final List<Map<String, dynamic>> reviews = allReviews;
    final bool interruptible = canInterrupt(now);
    // Moot once the session has read the follow-up, or has stopped by itself.
    final String? interruptRequestedAt =
        status == FeedbackStatus.working && unreadFollowUpsIn(json).isNotEmpty
        ? session?.interruptRequestedAt
        : null;
    final List<String> superseded = _supersededSessions;
    // Whatever it stands as since, its work is still with that session.
    final FeedbackSession? bumped = bumpedSession;
    final int pastSessionCount = pastSessions(status).length;
    final List<Map<String, Object>> sessionTokens = [
      for (final session in sessionsOfAllRounds)
        if (session.tokensUsed > 0)
          {'startedAt': session.startedAt, 'total': session.tokensUsed},
    ];
    final StoredFeedback itemOfWork = joint == null
        ? this
        : all.firstWhereOrNull((other) => other.id == joint['withId']) ?? this;
    final bool isNewToSession = session?.isUnread ?? false;
    final Map<String, dynamic>? progress = isNewToSession
        // Shown until the session that was given it while at work begins on it.
        ? const SessionProgressRecord({}).json.patched({
            'step': 'Given to a session already at work, which reads it next',
            'updatedAt': session!.startedAt,
          })
        : shownLive?.progress;
    return (Map<String, dynamic>.of(json)..remove('rounds')).patched({
      'conversation': json['conversation'] == null
          ? null
          : conversation.withPickUps({
              for (final review in reviews) review.text('answeredAt'),
            }),
      'status': blockedOn != null ? FeedbackStatus.blocked.name : status.name,
      // Beside the status, not one of them: an app installed before this knows
      // no more statuses, and would fail to read the whole list.
      'isShipping':
          status == FeedbackStatus.working &&
              session != null &&
              !session.isUnread &&
              _isShipping(session)
          ? true
          : null,
      'holdsBay': bays.holdsBay(this) ? true : null,
      'bayHeldSince': bays.heldSince(this)?.asServiceTime,
      'answerWait': bays.answerWaitOf(this)?.name,
      'hasSessionUnderWay': hasSessionUnderWay(now) ? true : null,
      'canEdit': isUnstartedAt(now) ? true : null,
      // For the factory, which finishes it: pictures are served on their own.
      'shipment': result != null ? null : _servedShipment,
      'sentBack': _servedSentBack,
      // When its session let go of its bay, kept once resolved.
      'shippedAt': result != null
          ? result['shippedAt']
          : currentRound.shipment?['at'],
      'stuckShipment': _stuckShipment(now),
      'blockedOn': blockedOn,
      // Its turn for a session, from 0; null where none is coming as it stands.
      'queuePosition': queuePosition,
      'updateTurn': updateTurn?.toJson(),
      'isUpdateYetToBegin': isUpdateYetToBegin ? true : null,
      'sharedSession': _sharedSession(all),
      'joint': joint,
      // For the Mac: what was decided about an item the user was asked about.
      'route': status == FeedbackStatus.waiting ? _settledRoute(now) : null,
      'designFirstStep': designFirstStep?.name,
      'designReview': designReview,
      'buildReview': buildReview,
      'reviews': reviews.isEmpty ? null : reviews,
      'startedAt': sessions
          .firstWhereOrNull(
            (earlier) => !const [
              'neverBegan',
              'handedBack',
              'takenBack',
            ].contains(earlier.end),
          )
          ?.startedAt,
      'hasHadSession': sessions.isEmpty ? null : true,
      'isNewToSession': session?.json['isUnread'],
      'claudeSession': session?.claudeSession,
      'urgent': isUrgent ? true : null,
      // Stopped to free its bay for an urgent item: that session goes on.
      'bumpedSession': bumped?.claudeSession,
      'bumpedFor': bumped?.json['bumpedFor'],
      // Which session slot it took, also once resolved: items sharing one took
      // no other.
      'workedInSession': itemOfWork._workedInSession,
      'claudeAppSession': itemOfWork._claudeAppSession,
      'supersededSessions': superseded.isEmpty ? null : superseded,
      'reviewAskerSession': _reviewAskerSession,
      'sessionStartedAt': session?.json['startedAt'],
      // What its session asks the user, until the answer has reached it.
      'question': switch (unsettledQuestion) {
        null => null,
        final question => {
          'askedAt': question.askedAt,
          'answeredAt': ?question.answeredAt,
          // For the Mac, which gives its session a bay for it, or brings it when
          // no hook has.
          if (question.isAnswerDue(now)) 'isAnswerDue': true,
        },
      },
      'progress': progress == null
          ? null
          : SessionProgressRecord(progress).served(
              stoppedAt: isNewToSession
                  ? null
                  : shownLive?.stoppedAt ?? shownLive?.endedAt,
            ),
      'pastSessionCount': pastSessionCount == 0 ? null : pastSessionCount,
      // Of every session of every round, which the Dashboard adds up by day.
      'sessionTokens': sessionTokens.isEmpty ? null : sessionTokens,
      // Only a session the starter began has an id to stop it by.
      'canStop': hasSessionUnderWay(now) && session?.stopRequestedAt == null
          ? true
          : null,
      'stopRequestedAt': session?.stopRequestedAt,
      'canInterrupt': interruptible ? true : null,
      'interruptRequestedAt': interruptRequestedAt,
      // For the Mac: asked for, and nothing is shipping right now.
      'isInterruptDue': interruptRequestedAt != null && interruptible
          ? true
          : null,
      'stoppedByUserAt': stoppedByUser?.endedAt,
      'takenBackAt': takenBack?.endedAt,
      'resolvedAt': result?['at'],
      'resolution': result?['resolution'],
      'changeSummary': result?['changeSummary'],
      'shippedScreens': (result ?? currentRound.shipment)?['screens'],
      'hasBeforeScreenshot': result?['before'] != null ? true : null,
      'hasAfterScreenshot': result?['after'] != null ? true : null,
    });
  }
}

/// The turn a session had on another item.
class const _TurnOnAnother({
  required final String feedbackId,
  required final bool isOpen,
  required final String reportedAt,
});
