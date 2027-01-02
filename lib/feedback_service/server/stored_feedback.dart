import '../../session_bays/answer_wait.dart';
import '../campaign.dart';
import 'conversation.dart';
import 'session_question.dart';
import 'stored_json.dart';

/// Feedback as `feedback.json` holds it: what was sent, the conversation since,
/// and the rounds of work on it.
///
/// Feedback is worked on in rounds. The first begins when it is sent, and each
/// follow-up on a resolved item begins another. A round is what happened in it:
///
///     { sessions, startingAt?, routing?, reviews?, shipment?, sentBack?, joint?,
///       blocks?, result?, earlierResult? }
///
/// `startingAt` is when the Mac set about starting a session on it, until that
/// session is recorded: it can be reading the item before then.
///
/// `sentBack` is what the factory last gave back: `{ at, cause, reason }`.
///
/// `blocks` lists what the item waits for, each `{ onId, at, reason,
/// resolvedAt? }`. It has no session meanwhile. Resolving one of those items
/// marks its entry; once none is left to resolve, or the item itself is, the
/// list goes, so it is there only while something holds. Rounds recorded when
/// an item could wait for one only have it as `block`.
///
/// `shipment` is what the session that shipped it left for the factory: `{ at,
/// apps, resolution, changeSummary, preApprovalQuote?, before?, after?,
/// screens?, landed? }`, `landed` being what the release train answered. The
/// session ends with it. The factory lands, installs and resolves it, or takes
/// the shipment back, and then another session is needed.
///
/// A round with a result is resolved. A question its session asks afterwards
/// takes the result back, as `earlierResult`, and reopens the round until the
/// session resolves it again.
///
/// `routing` is the question of which session takes a new item, asked when that
/// is unsure: `{ id, askedAt, reason, options: [{ label, description,
/// claudeSession? }], answeredAt?, answer? }`. The option without a session is
/// one of the item's own, which is also what silence gets.
///
/// `joint` says the item is worked on as one with another, `{ withId, at,
/// reason?, isUnread? }`: it has no session of its own, the one on `withId` does
/// its work, and it is resolved before that one is, or split off. `isUnread`
/// until that session has been told. `withId` is never itself joined to a third.
///
/// `reviews` is every time design-first feedback was handed to the user in that
/// round, oldest first, each `{ kind: design | build, ... }` and, once
/// answered, with the answer. None is dropped when a later one is asked, so what
/// was shown and decided can be looked up again.
///
/// and a session, which is one attempt by one Claude Code session:
///
///     { startedAt, claudeSession?, isIsolated?, hasJoined?, joinReason?, isUnread?,
///       progress?, question?, claudeAppSession?, stoppedAt?, stopRequestedAt?, interruptRequestedAt?, endedAt?, end? }
///
/// `claudeSession` is its short id in `claude agents`; only sessions that the
/// starter began have one. `isIsolated` says it works in a copy of the code of
/// its own, or in one it shares with the session's other items. `question` is
/// what it last asked the user: see [SessionQuestion]. `hasJoined`
/// says the session was at work on something else when it was given this, and
/// `isUnread` that it has yet to read it. `stoppedAt` is when its turn ended
/// with the feedback still open; it may go on from there. `stopRequestedAt` is
/// when the user asked to have it stopped, which the Mac then does.
/// `interruptRequestedAt` is when the user asked to have what it runs cut off so
/// it reads their follow-up now; the Mac stops it and continues the same
/// session. `end` is why it never will:
///   resolved     it closed the feedback
///   joined       the item became one work with another, whose session does it
///   blocked      the item was blocked on another
///   handedOver   it asked the user for a review
///   shipped      it left a finished change to the factory
///   bumped       it was stopped to free its bay for an urgent item, which
///                `bumpedFor` names; the same session goes on once one is free
///   asked        the user answered what it asked when no hook was left to bring
///                the answer; the same session goes on with it
///   neverBegan   it ended, or was given up on, before it did anything
///   replaced     another session took the feedback over, or it was stopped for
///                another item it shared
///   handedBack   it was given this while at work on something else, and did not
///                take it
///   takenBack    it was given this while at work on something else, and the
///                user took it back before it was read; that session goes on
///                with the rest
///   stoppedByUser
///
/// `earlierMessages` is what `message` said before each edit, oldest first, each
/// `{ message, replacedAt, replacedBy: user | agent }`.
extension type const StoredFeedback(Map<String, dynamic> json)
    implements Object {
  String get id => json.text('id')!;
  String get sentAt => json.text('sentAt')!;
  String? get summary => json.text('summary');
  String get app => json.text('app')!;
  String get message => json.text('message')!;
  String? get platform => json.text('platform');

  /// The headings it lists, when it is a flaky tests item.
  List<String> get flakyTests =>
      (json['flakyTests'] as List<dynamic>? ?? const []).cast<String>();
  bool get isDesignFirst => json['designFirst'] == true;

  Conversation get conversation => Conversation(json.objects('conversation'));

  /// A follow-up of the user's makes it an item for a session of its own,
  /// whatever was asked. An agent's answers no question of theirs.
  bool get isFollowedUpByUser => conversation.messages.any(
    (message) => message['kind'] == 'followUp' && message['from'] == 'user',
  );

  List<FeedbackRound> get rounds =>
      json.objects('rounds') as List<FeedbackRound>;

  FeedbackRound get currentRound => rounds.last;

  bool get isResolved => currentRound.result != null;

  /// The user wants it done ahead of all else: it takes a session bay at once
  /// and ships on a release train of its own.
  bool get isUrgent => currentRound.isUrgent && !isResolved;

  /// Whether it, or an item of [all] worked as one with it, is urgent.
  bool isUrgentWork(List<StoredFeedback> all) =>
      isUrgent ||
      all.any(
        (other) => other.isUrgent && other.currentRound.joint?['withId'] == id,
      );

  /// The session that was stopped to free its bay for an urgent item, and has
  /// yet to go on with this one; null when none was.
  FeedbackSession? get bumpedSession {
    final FeedbackSession? last = currentRound.sessions.lastOrNull;
    return !isResolved && last?.end == 'bumped' ? last : null;
  }

  /// The session that has it, or null when none does.
  FeedbackSession? get openSession {
    final FeedbackSession? session = currentRound.sessions.lastOrNull;
    return session?.end != null ? null : session;
  }

  /// What the session that has it asks the user or was answered, until that is
  /// settled.
  SessionQuestion? get unsettledQuestion {
    final SessionQuestion? question = openSession?.question;
    return question == null || question.isSettled ? null : question;
  }

  /// The sessions of every round, oldest first.
  Iterable<FeedbackSession> get sessionsOfAllRounds =>
      rounds.expand((round) => round.sessions);

  /// The campaign that filed it to update a list, and the repo whose list that
  /// is. An item from before campaigns kept lists has the first alone.
  String? get campaignId => json.text('campaignId');
  String? get campaignRepo => json.text('campaignRepo');
  bool get isCampaignUpdate => campaignRepo != null;

  /// Whether its session has used more than an update of one list may.
  bool get passedUpdateTokenCap =>
      isCampaignUpdate &&
      (openSession?.tokensUsed ?? 0) > Campaign.updateTokenCap;

  /// What its own session waits for around an answer of the user's, or null. A
  /// session with other items may wait on account of those: see [FeedbackBays].
  AnswerWait? get sessionWait {
    if (isResolved || currentRound.shipment != null) return null;
    final FeedbackSession? session = openSession;
    if (unsettledQuestion case final question?) {
      if (question.isOpen) return AnswerWait.user;
      return question.isHeldForBay ? AnswerWait.bay : null;
    }
    return session != null &&
            session.stoppedAt == null &&
            session.answerPauses.any((pause) => pause.until == null)
        ? AnswerWait.user
        : null;
  }

  bool get isDropped => currentRound.result?['isDropped'] == true;

  /// Every review of the feedback, oldest first.
  List<Map<String, dynamic>> get allReviews => [
    for (final round in rounds) ...round.reviews,
  ];

  StoredFeedback patched(Map<String, Object?> changes) =>
      StoredFeedback(json.patched(changes));

  /// The rounds with [changes] made to the current one.
  List<Map<String, dynamic>> roundsWithCurrent(Map<String, Object?> changes) =>
      [
        ...json.objects('rounds').take(rounds.length - 1),
        currentRound.json.patched(changes),
      ];

  StoredFeedback withCurrentRound(Map<String, Object?> changes) =>
      patched({'rounds': roundsWithCurrent(changes)});

  /// With [changes] made to the latest session of the current round.
  StoredFeedback withLatestSession(Map<String, Object?> changes) {
    final List<Map<String, dynamic>> sessions = currentRound.json.objects(
      'sessions',
    );
    return withCurrentRound({
      'sessions': [
        ...sessions.take(sessions.length - 1),
        sessions.last.patched(changes),
      ],
    });
  }

  /// With [changed] made to the progress of every session that reported any,
  /// those that are over included.
  StoredFeedback withEachProgress(
    Map<String, dynamic> Function(Map<String, dynamic> progress) changed,
  ) => patched({
    'rounds': [
      for (final round in json.objects('rounds'))
        round.patched({
          'sessions': [
            for (final session in round.objects('sessions'))
              if (FeedbackSession(session).progress case final progress?)
                session.patched({'progress': changed(progress)})
              else
                session,
          ],
        }),
    ],
  });

  /// The current round's sessions once the one that has it, if any, is over.
  List<Map<String, dynamic>> sessionsEnded(
    String end, {
    Map<String, Object?> marks = const {},
  }) => [
    for (final session in currentRound.json.objects('sessions'))
      session['end'] != null
          ? session
          : session.patched({
              ...marks,
              'stoppedAt': null,
              'endedAt': DateTime.now().asServiceTime,
              'end': end,
            }),
  ];
}

extension type const FeedbackRound(Map<String, dynamic> json)
    implements Object {
  List<FeedbackSession> get sessions =>
      json.objects('sessions') as List<FeedbackSession>;
  List<Map<String, dynamic>> get reviews => json.objects('reviews');
  bool get isUrgent => json['urgent'] == true;
  String? get startingAt => json.text('startingAt');
  Map<String, dynamic>? get routing => json.object('routing');
  Map<String, dynamic>? get shipment => json.object('shipment');
  Map<String, dynamic>? get sentBack => json.object('sentBack');
  Map<String, dynamic>? get joint => json.object('joint');
  List<StoredBlocker> get blockers =>
      [?json.object('block'), ...json.objects('blocks')] as List<StoredBlocker>;
  List<String> get openBlockerIds => [
    for (final blocker in blockers)
      if (blocker.isOpen) blocker.onId,
  ];
  Map<String, dynamic>? get result => json.object('result');
  Map<String, dynamic>? get earlierResult => json.object('earlierResult');
}

extension type const StoredBlocker(Map<String, dynamic> json)
    implements Object {
  String get onId => json.text('onId')!;
  String get reason => json.text('reason')!;
  bool get isOpen => json['resolvedAt'] == null;
}

extension type const FeedbackSession(Map<String, dynamic> json)
    implements Object {
  String get startedAt => json.text('startedAt')!;
  String? get claudeSession => json.text('claudeSession');

  /// Whether it is the Claude Code session with the full id [sessionId], of which
  /// [claudeSession] is the start.
  bool isOf(String sessionId) =>
      claudeSession != null &&
      claudeSession!.isNotEmpty &&
      sessionId.startsWith(claudeSession!);
  bool get isIsolated => json['isIsolated'] == true;
  bool get hasJoined => json['hasJoined'] == true;
  bool get isUnread => json['isUnread'] == true;
  Map<String, dynamic>? get progress => json.object('progress');
  SessionQuestion? get question => json.object('question') as SessionQuestion?;

  /// Whether the question it asked last is the one with these ids.
  bool hasAsked(String filedUnder, Object? id) =>
      question?.filedUnder == filedUnder && question?.id == id;

  /// When it waited for the user to answer, and for a bay to go on in.
  List<AnswerPause> get answerPauses {
    final List<Map<String, dynamic>> spans =
        progress?.objects('spans') ?? const [];
    final SessionQuestion? asked = question;
    return [
      for (final (index, span) in spans.indexed)
        if (span['activity'] == 'waiting')
          AnswerPause(
            from: span.text('at')!,
            until: spans.elementAtOrNull(index + 1)?.text('at') ?? endedAt,
          ),
      if (asked != null)
        AnswerPause(
          from: asked.askedAt,
          until: asked.bayGivenAt ?? asked.settledAt ?? endedAt,
        ),
    ];
  }

  int get tokensUsed => (progress?.object('tokens')?.values ?? const []).fold(
    0,
    (sum, count) => sum + (count as int),
  );
  Map<String, dynamic>? get claudeAppSession => json.object('claudeAppSession');
  String? get stoppedAt => json.text('stoppedAt');
  String? get stopRequestedAt => json.text('stopRequestedAt');
  String? get interruptRequestedAt => json.text('interruptRequestedAt');
  String? get endedAt => json.text('endedAt');
  String? get end => json.text('end');

  /// Whether it is over and nothing of its work goes on: the session that takes
  /// the item next reads it afresh.
  bool get leftNothingBegun =>
      end != null &&
      (isUnread ||
          const [
            'neverBegan',
            'handedBack',
            'takenBack',
            'blocked',
          ].contains(end));
}

/// A stretch in which a session could not go on without the user's answer, or
/// without a bay once it had that. [until] is null while it lasts.
class const AnswerPause({required final String from, final String? until});
