import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:path/path.dart' as path;

import '../../feedback/feedback_status.dart';
import '../session_contract.dart';
import '../random_id.dart';
import 'conversation.dart';
import 'feedback_refusal.dart';
import 'feedback_standing.dart';
import 'session_progress_record.dart';
import 'session_question.dart';
import 'stored_feedback.dart';
import 'stored_json.dart';

/// A picture the user attached, as it arrived.
class const AttachedPicture({
  required final Uint8List bytes,
  final Uint8List? markedBytes,
  final Object? markup,
});

/// A picture a session hands over with a review; [option] is the design it
/// shows.
class const PictureForReview({
  required final String label,
  required final Uint8List bytes,
  final String? option,
});

/// PNGs of a fix, shown before and after.
class const FixScreenshots({final Uint8List? before, final Uint8List? after});

/// A flaky test as the release train sends it, to be listed by [heading].
class const ListedFlakyTest({
  required final String heading,
  required final String app,

  /// What failed, ending in a line that says where all of it is kept.
  required final String details,
});

/// The flaky tests item that took the tests, null when an open item listed
/// every one of them, and the headings added to it.
class const FlakyFiling({
  final String? id,
  final List<String> added = const [],
});

/// The unresolved items of [all] that are worked as one under [id].
extension JoinedFeedback on List<StoredFeedback> {
  List<StoredFeedback> joinedTo(String id) => [
    for (final feedback in this)
      if (!feedback.isResolved && feedback.currentRound.joint?['withId'] == id)
        feedback,
  ];
}

/// Feedback on disk, one folder each: `<id>/feedback.json`, plus
/// `<id>/screenshot.png` when one was sent and `<id>/marked_screenshot.png` when
/// the user marked it, `<id>/review_*` for the pictures of its reviews,
/// `<id>/message_*` for those the user sent with it or said since, and
/// `<id>/result_<round>_*` for those of each round's fix, and
/// `<id>/changes.json` for the combined diff of the code it put on main. What
/// feedback.json holds is described on [StoredFeedback] and [Conversation]. A
/// folder without feedback.json is a save that never finished and does not count
/// as feedback.
///
/// Every item is also held in memory, read once by [open] and replaced by each
/// write once that is on disk. Reads answer from there, and only pictures and
/// diffs are opened when asked for. So nothing else may change a feedback.json
/// while a store is open on it: the store would not see it, and would write over
/// it. What it hands out refuses to be changed.
class FeedbackStore._(final String root) {
  static const _maxFilesOpenAtStart = 32;

  /// Said for a follow-up that is only pictures.
  static const _picturesOnly = 'See the pictures.';

  static const _unreadFollowUp = FeedbackRefusal(
    409,
    'There is a follow-up no session has read. Read it with get_feedback and do what it asks first',
  );

  /// Each as its feedback.json has it, by id.
  final Map<String, StoredFeedback> _items = {};

  /// Those whose feedback.json is there but could not be read. They are not
  /// listed, and never written.
  final Set<String> _unreadableIds = {};

  /// Settles when the latest change has been written.
  Future<void> _changes = Future.value();

  /// Reads every item under [root], which is made when it is not there. One that
  /// cannot be read is named to [log] and left out.
  static Future<FeedbackStore> open(
    String root, {
    required void Function(String line) log,
  }) async {
    await Directory(root).create(recursive: true);
    final store = FeedbackStore._(root);
    final List<String> folderNames = [
      await for (final entry in Directory(root).list())
        if (entry is Directory) path.basename(entry.path),
    ];
    for (final namesReadTogether in folderNames.slices(_maxFilesOpenAtStart)) {
      await Future.wait([
        for (final name in namesReadTogether) store._load(name, log),
      ]);
    }
    return store;
  }

  Future<void> _load(String id, void Function(String line) log) async {
    try {
      final Uint8List? stored = await _readOrNull(id, 'feedback.json');
      if (stored != null) _items[id] = _itemFrom(id, utf8.decode(stored));
    } on Object catch (error) {
      // Errors too: JSON of another shape fails its casts.
      _unreadableIds.add(id);
      log('Feedback $id cannot be read, so it is left out: $error');
    }
  }

  /// The item [id] as [stored] in its feedback.json. Throws when that is not
  /// what every listing needs of an item.
  static StoredFeedback _itemFrom(String id, String stored) {
    final Map<String, dynamic> json =
        jsonDecode(stored) as Map<String, dynamic>;
    if (json['id'] != id ||
        json['app'] is! String ||
        json['message'] is! String ||
        json['sentAt'] is! String ||
        json['conversation'] is! List? ||
        json.objects('rounds').isEmpty) {
      throw const FormatException('Not feedback, or not of this id');
    }
    return StoredFeedback(
      StoredFeedback(json)
          .withReviewsListed
          .withFinishedPlansTicked
          .json
          .frozen,
    );
  }

  File get _dashboardSnapshot =>
      File(path.join(root, 'dashboard-snapshot.json'));

  /// Replaces the Dashboard as the Mac last saw it.
  Future<void> saveDashboardSnapshot(Map<String, dynamic> report) async {
    await Directory(root).create(recursive: true);
    await File('${_dashboardSnapshot.path}.writing')
        .writeAsString(jsonEncode(report));
    await File('${_dashboardSnapshot.path}.writing')
        .rename(_dashboardSnapshot.path);
  }

  /// Null before the Mac has left one.
  Future<Object?> dashboardSnapshot() async => await _dashboardSnapshot.exists()
      ? jsonDecode(await _dashboardSnapshot.readAsString())
      : null;

  /// Keeps the first save of an id, so a sender that missed the reply can send
  /// again, whatever became of its [blockers] since. It is blocked on those from
  /// the start; when one is refused, nothing is saved.
  Future<void> save(
    Map<String, dynamic> feedback, {
    Uint8List? screenshot,
    Uint8List? markedScreenshot,
    List<AttachedPicture> pictures = const [],
    Map<String, Object?> firstRound = const {},
    List<StoredBlocker> blockers = const [],
  }) => _inTurn(() async {
    final String id = feedback.text('id')!;
    if (await find(id) != null) return;
    // As a failure of the service, so that the sender keeps what it has.
    if (_unreadableIds.contains(id)) {
      throw FeedbackRefusal(500, 'Feedback $id is there but cannot be read');
    }
    await _requireBlocksCanLift(id, blockers);
    await Directory(path.join(root, id)).create(recursive: true);
    if (screenshot != null) {
      await _file(id, 'screenshot.png').writeAsBytes(screenshot);
    }
    if (markedScreenshot != null) {
      await _file(id, 'marked_screenshot.png').writeAsBytes(markedScreenshot);
    }
    // Named as those of a message, the one that began the conversation.
    final List<Map<String, dynamic>> kept = await _keepPictures(
      id,
      id,
      pictures,
    );
    await _write(
      StoredFeedback({
        ...feedback,
        if (kept.isNotEmpty) 'pictures': kept,
        'rounds': [
          {
            'sessions': <Map<String, dynamic>>[],
            ...firstRound,
            if (blockers.isNotEmpty)
              'blocks': [
                // Named twice, an item keeps the last reason, as in [block].
                for (final blocker in {
                  for (final blocker in blockers) blocker.onId: blocker,
                }.values)
                  blocker.json,
              ],
          },
        ],
      }),
    );
  });

  /// Lists [tests] in the flaky tests item that no session has started, or in a
  /// new one, leaving out those an open item already lists. It takes its turn
  /// among the other changes, so that a session that starts the item has read
  /// all that is in it.
  Future<FlakyFiling> addFlakyTests(
    List<ListedFlakyTest> tests, {
    required String itemOpening,
    required String sentAt,

    /// Past this many characters of message, a test is listed by the last line
    /// of its details alone.
    required int maxLength,
  }) => _inTurn(() async {
    final DateTime now = DateTime.parse(sentAt);
    final List<StoredFeedback> open = [
      for (final feedback in await all())
        if (feedback.flakyTests.isNotEmpty &&
            feedback.statusAt(now) != FeedbackStatus.resolved)
          feedback,
    ];
    final Set<String> listed = {
      for (final feedback in open) ...feedback.flakyTests,
    };
    final List<ListedFlakyTest> added = {
      for (final test in tests)
        if (!listed.contains(test.heading)) test.heading: test,
    }.values.toList();
    if (added.isEmpty) return const FlakyFiling();
    final StoredFeedback? unstarted = open.firstWhereOrNull(
      // One blocked on other items would keep them waiting with it.
      (feedback) =>
          feedback.isUnstartedAt(now) &&
          feedback.statusAt(now) == FeedbackStatus.waiting,
    );
    final String message = added.fold(unstarted?.message ?? itemOpening, (
      message,
      test,
    ) {
      final String whole = '\n\n## ${test.heading}\n${test.details}';
      return message.length + whole.length <= maxLength
          ? '$message$whole'
          : '$message\n\n## ${test.heading}\n${test.details.split('\n').last}';
    });
    final Set<String> apps = {
      if (unstarted != null) unstarted.app,
      for (final test in added) test.app,
    };
    final Map<String, Object?> changes = {
      'app': apps.length == 1 ? apps.single : 'workbench',
      'message': message,
      'flakyTests': [
        ...?unstarted?.flakyTests,
        for (final test in added) test.heading,
      ],
    };
    final StoredFeedback item =
        unstarted?.patched(changes) ??
        StoredFeedback({
          'id': randomId(),
          'sentAt': sentAt,
          'platform': 'release train',
          'hasScreenshot': false,
          'ownSession': true,
          'rounds': [
            {'sessions': <Map<String, dynamic>>[]},
          ],
          ...changes,
        });
    await Directory(path.join(root, item.id)).create(recursive: true);
    await _write(item);
    return FlakyFiling(
      id: item.id,
      added: [for (final test in added) test.heading],
    );
  });

  /// Oldest first, and by id when sent at the same moment, so that a restart
  /// lists them alike.
  Future<List<StoredFeedback>> all() async =>
      _items.values.toList()..sort((a, b) {
        final int bySentAt = a.sentAt.compareTo(b.sentAt);
        return bySentAt != 0 ? bySentAt : a.id.compareTo(b.id);
      });

  Future<StoredFeedback?> find(String id) async => _items[id];

  Future<Uint8List?> screenshotOf(String id) =>
      _readOrNull(id, 'screenshot.png');

  Future<Uint8List?> markedScreenshotOf(String id) =>
      _readOrNull(id, 'marked_screenshot.png');

  /// Replaces what it says with [message], and keeps what it said before. A
  /// [message] it already has changes nothing, so a sender that missed the reply
  /// can send again. Refused once a session may have read it: sessions start in
  /// turn with this, so none starts on text that changes afterwards.
  Future<void> edit(
    String id, {
    required String message,
    required String editedBy,
    required DateTime now,
  }) => _update(id, (feedback) {
    if (feedback.message == message) return feedback;
    final String? refusal = feedback.reasonNotEditableAt(now);
    if (refusal != null) {
      throw FeedbackRefusal(
        409,
        '$refusal, so its message can no longer be edited. Add a follow-up instead',
      );
    }
    return feedback.patched({
      'message': message,
      'earlierMessages': [
        ...feedback.json.objects('earlierMessages'),
        {
          'message': feedback.message,
          'replacedAt': now.asServiceTime,
          'replacedBy': editedBy,
        },
      ],
      // Of a session that gave it up, about what it said then.
      'summary': null,
      'shortName': null,
    });
  });

  /// The Mac is about to start a session on it, which may read it before
  /// [start] is recorded.
  Future<void> noteStarting(String id) => _update(
    id,
    (feedback) =>
        feedback.withCurrentRound({'startingAt': DateTime.now().asServiceTime}),
  );

  /// A session takes it, now, from any that had it. [hasJoined] when that
  /// session is at work on something else and has yet to be told, with why it
  /// went there.
  Future<void> start(
    String id, {
    String? claudeSession,
    bool isIsolated = false,
    bool hasJoined = false,
    String? joinReason,
  }) {
    final String startedAt = DateTime.now().asServiceTime;
    return _update(
      id,
      (feedback) => feedback.withCurrentRound({
        'joint': null,
        'startingAt': null,
        'sessions': [
          ...feedback.sessionsEnded('replaced'),
          {
            'startedAt': startedAt,
            'claudeSession': ?claudeSession,
            'isIsolated': isIsolated,
            if (hasJoined) ...{
              'hasJoined': true,
              'joinReason': ?joinReason,
              'isUnread': true,
            },
          },
        ],
      }),
    );
  }

  /// From now on it is worked on as one with the item [withId], by whatever
  /// session has that one: its own session, if it has one, is over.
  Future<void> join(String id, String withId, String? reason) => _update(
    id,
    (feedback) => feedback.withCurrentRound({
      'joint': {
        'withId': withId,
        'at': DateTime.now().asServiceTime,
        'reason': ?reason,
        'isUnread': true,
      },
      'routing': null,
      'sessions': feedback.sessionsEnded('joined'),
    }),
  );

  /// It goes back to waiting for a session of its own.
  Future<void> split(String id) =>
      _update(id, (feedback) => feedback.withCurrentRound({'joint': null}));

  /// Refuses [blockers] of the item [id], saved or about to be, that would never
  /// lift. Called in turn, so that none is resolved before the block is written:
  /// resolving it is what lifts the block.
  Future<void> _requireBlocksCanLift(
    String id,
    List<StoredBlocker> blockers,
  ) async {
    if (blockers.isEmpty) return;
    Never refuse(String why) => throw FeedbackRefusal(409, why);
    final List<StoredFeedback> everyItem = await all();
    for (final StoredBlocker(:onId) in blockers) {
      final StoredFeedback? blockingItem = everyItem.firstWhereOrNull(
        (feedback) => feedback.id == onId,
      );
      if (blockingItem == null) refuse('There is no item $onId to block it on');
      if (onId == id || blockingItem.waitsOn(id, everyItem)) {
        refuse('That would make it wait on itself');
      }
      if (blockingItem.isResolved) refuse('$onId is resolved already');
    }
  }

  /// It waits until the item [added] names is resolved too, and its session, if
  /// it has one, is over. One the user had stopped or taken back goes on by
  /// itself then. A second block on the same item replaces its reason. Refused
  /// when it would never lift.
  Future<void> block(String id, StoredBlocker added) => _update(id, (feedback) {
    final List<Map<String, dynamic>> sessions = feedback.sessionsEnded(
      'blocked',
    );
    return _withBlockers(feedback, [
      for (final blocker in feedback.currentRound.blockers)
        if (blocker.onId != added.onId) blocker.json,
      added.json,
    ]).withCurrentRound({
      'routing': null,
      'sessions': [
        for (final (index, session) in sessions.indexed)
          index == sessions.length - 1 &&
                  const ['stoppedByUser', 'takenBack'].contains(session['end'])
              ? session.patched({'end': 'blocked'})
              : session,
      ],
    });
  }, requiring: () => _requireBlocksCanLift(id, [added]));

  /// Stops it waiting for [onId], or for anything when that is null.
  Future<void> unblock(String id, {String? onId}) => _update(
    id,
    (feedback) => _withBlockers(feedback, [
      if (onId != null)
        for (final blocker in feedback.currentRound.blockers)
          if (blocker.onId != onId) blocker.json,
    ]),
  );

  /// [blockers] stay only while one of them is still to be resolved.
  StoredFeedback _withBlockers(
    StoredFeedback feedback,
    List<Map<String, dynamic>> blockers,
  ) => feedback.withCurrentRound({
    'block': null,
    'blocks': (blockers as List<StoredBlocker>).any((blocker) => blocker.isOpen)
        ? blockers
        : null,
  });

  /// Asks the user which session takes it: see [StoredFeedback].
  Future<void> askRouting(
    String id, {
    required String reason,
    required List<Map<String, dynamic>> options,
  }) {
    final Map<String, dynamic> routing = {
      'id': randomId(),
      'askedAt': DateTime.now().asServiceTime,
      'reason': reason,
      'options': options,
    };
    return _update(
      id,
      (feedback) => feedback.withCurrentRound({'routing': routing}),
    );
  }

  /// False when that question is no longer open. [answer] is the label of one of
  /// its options.
  Future<bool> answerRouting(
    String id,
    Object? routingId,
    String answer,
    String question,
  ) async {
    bool isTaken = false;
    await _update(id, (feedback) {
      final Map<String, dynamic>? routing = feedback.currentRound.routing;
      if (routing == null ||
          routing['id'] != routingId ||
          routing['answeredAt'] != null) {
        return feedback;
      }
      isTaken = true;
      final String answeredAt = DateTime.now().asServiceTime;
      return feedback.patched({
        'rounds': feedback.roundsWithCurrent({
          'routing': {...routing, 'answer': answer, 'answeredAt': answeredAt},
        }),
        'conversation': feedback.conversation
            .withExchange(question: question, answer: answer, at: answeredAt)
            .messages,
      });
    });
    return isTaken;
  }

  /// Its session is over, or cannot start, and had done nothing.
  Future<void> neverBegan(String id) => _update(
    id,
    (feedback) => feedback.withCurrentRound({
      'startingAt': null,
      'sessions': feedback.sessionsEnded('neverBegan'),
    }),
  );

  /// Marks its current round urgent, or no longer. A session that was given it
  /// while at work on something else, and has yet to read it, gives it up: an
  /// urgent item gets a session of its own.
  Future<void> setUrgent(String id, {required bool isUrgent}) => _update(
    id,
    (feedback) => feedback.withCurrentRound({
      'urgent': isUrgent ? true : null,
      if (isUrgent && (feedback.openSession?.isUnread ?? false))
        'sessions': feedback.sessionsEnded('handedBack'),
    }),
  );

  /// Its session is being stopped to free a bay for [forId]. One that had yet
  /// to read it just gives it up.
  ///
  /// [forId] is the urgent item it makes room for; null when it is held because
  /// the Mac is not free.
  Future<void> bump(String id, {required String? forId}) => _update(
    id,
    (feedback) => feedback.openSession == null
        ? feedback
        : feedback.withCurrentRound({
            'sessions': feedback.openSession!.isUnread
                ? feedback.sessionsEnded('handedBack')
                : feedback.sessionsEnded(
                    'bumped',
                    marks: {'bumpedFor': ?forId},
                  ),
          }),
  );

  /// The session that was stopped for an urgent item goes on with it.
  Future<void> resumeBumped(String id) => _update(id, (feedback) {
    final FeedbackSession? bumped = feedback.bumpedSession;
    if (bumped == null) return feedback;
    return _withSessionGoingOn(
      feedback,
      bumped,
      step: bumped.json['bumpedFor'] == null
          ? 'Going on, as the Mac is free again'
          : 'Going on after making room for an urgent item',
    );
  });

  /// The session on it has a bay again, and may have the answer it waited for.
  /// False when none is held back.
  Future<bool> giveBay(String id) => _inTurn(() async {
    final StoredFeedback feedback = (await find(id))!;
    final SessionQuestion? question = feedback.unsettledQuestion;
    if (question == null || !question.isHeldForBay) return false;
    await _write(
      feedback.withLatestSession({
        'stoppedAt': null,
        'question': question.json.patched({
          'bayGivenAt': DateTime.now().asServiceTime,
        }),
      }),
    );
    await _endWaitOf(feedback.openSession!.claudeSession);
    return true;
  });

  /// [claudeSession] reads the user's answer now. Its hooks say so only with its
  /// next step, for each of its items.
  Future<void> _endWaitOf(String? claudeSession) async {
    final String now = DateTime.now().asServiceTime;
    for (final feedback in await all()) {
      final Map<String, dynamic>? progress = feedback.openSession?.progress;
      if (claudeSession == null ||
          feedback.openSession?.claudeSession != claudeSession ||
          progress?.objects('spans').lastOrNull?['activity'] != 'waiting') {
        continue;
      }
      await _write(
        feedback.withLatestSession({
          'progress': SessionProgressRecord(progress!).after({
            'step': 'Reading your answer',
            'activity': 'reading',
          }, now).json,
        }),
      );
    }
  }

  /// The session starter brings the session on it the answer to what it asked.
  /// False when its hook took the answer there after all.
  Future<bool> resumeAnswered(String id, DateTime now) async {
    bool isTaken = false;
    await _update(id, (feedback) {
      if (!(feedback.unsettledQuestion?.isAnswerDue(now) ?? false)) {
        return feedback;
      }
      isTaken = true;
      final FeedbackSession asker = feedback.openSession!;
      return _withSessionGoingOn(
        feedback.withCurrentRound({
          'sessions': feedback.sessionsEnded('asked'),
        }),
        asker,
        step: 'Going on with your answer',
      );
    });
    if (isTaken) {
      await _inTurn(
        () async => _endWaitOf((await find(id))!.openSession?.claudeSession),
      );
    }
    return isTaken;
  }

  /// With [earlier], whose record has ended, on it again. Its plan carries over;
  /// what it did before stays with the stretch that ended, so that the wait does
  /// not count as work.
  static StoredFeedback _withSessionGoingOn(
    StoredFeedback feedback,
    FeedbackSession earlier, {
    required String step,
  }) {
    final String at = DateTime.now().asServiceTime;
    return feedback.withCurrentRound({
      'sessions': [
        ...feedback.currentRound.sessions.map((session) => session.json),
        {
          'startedAt': at,
          for (final field in const [
            'claudeSession',
            'isIsolated',
            'hasJoined',
            'joinReason',
          ])
            field: ?earlier.json[field],
          'progress': {
            'plan': ?earlier.progress?['plan'],
            'step': step,
            'updatedAt': at,
          },
        },
      ],
    });
  }

  /// The session it was given to while at work on something else does not take
  /// it. One the user no longer wanted there waits for them, not for another
  /// session.
  Future<void> handBack(String id) => _update(
    id,
    (feedback) => feedback.withCurrentRound({
      'sessions': feedback.sessionsEnded(
        feedback.openSession?.stopRequestedAt != null
            ? 'takenBack'
            : 'handedBack',
      ),
    }),
  );

  /// The user wants the session on it stopped, which the Mac has yet to do. A
  /// session that has yet to read it is at work on something else: the item is
  /// taken back from it at once, and it is not stopped.
  Future<void> requestStop(String id) {
    final String at = DateTime.now().asServiceTime;
    return _update(id, (feedback) {
      final bool isTakenBack = feedback.openSession?.isUnread ?? false;
      final StoredFeedback stopping = isTakenBack
          ? feedback.withCurrentRound({
              'sessions': feedback.sessionsEnded(
                'takenBack',
                marks: {'stopRequestedAt': at},
              ),
            })
          : feedback.withLatestSession({'stopRequestedAt': at});
      return stopping.patched({
        'conversation': feedback.conversation
            .withMessage(
              from: 'user',
              text: isTakenBack ? 'Take it back.' : 'Stop the session.',
              at: at,
            )
            .messages,
      });
    });
  }

  /// The factory wants the session on it stopped for now, which the Mac has yet
  /// to do. Nothing is said in the user's name.
  Future<void> requestHold(String id) => _update(
    id,
    (feedback) => feedback.withLatestSession({
      'stopRequestedAt': DateTime.now().asServiceTime,
    }),
  );

  /// The user wants the session on it to read their follow-up now.
  Future<void> requestInterrupt(String id) => _update(
    id,
    (feedback) => feedback.withLatestSession({
      'interruptRequestedAt': DateTime.now().asServiceTime,
    }),
  );

  /// The open sessions that are the one on [id], by the items they are on.
  Future<List<String>> _idsSharingSessionWith(String? claudeSession) async => [
    for (final feedback in await all())
      if (feedback.openSession != null &&
          feedback.openSession!.claudeSession == claudeSession)
        feedback.id,
  ];

  /// The Mac has interrupted the session on [id], which answers what was asked
  /// on every item that session has.
  Future<void> interrupted(String id) async {
    final String? claudeSession = (await find(id))?.openSession?.claudeSession;
    if (claudeSession == null) return;
    for (final sharingId in await _idsSharingSessionWith(claudeSession)) {
      await _update(
        sharingId,
        (feedback) => feedback.openSession?.interruptRequestedAt != null
            ? feedback.withLatestSession({'interruptRequestedAt': null})
            : feedback,
      );
    }
  }

  /// The Mac has stopped the session on [id], as the user asked. Other items it
  /// shared were not to be stopped, and go to another session.
  Future<void> stopped(String id) async {
    final FeedbackSession? stoppedSession = (await find(id))?.openSession;
    if (stoppedSession?.stopRequestedAt == null) return;
    for (final sharingId in await _idsSharingSessionWith(
      stoppedSession!.claudeSession,
    )) {
      await _update(
        sharingId,
        (feedback) => feedback.withCurrentRound({
          'sessions': feedback.sessionsEnded(
            feedback.openSession?.stopRequestedAt != null
                ? 'stoppedByUser'
                : 'replaced',
          ),
        }),
      );
    }
  }

  /// Hands design-first feedback to the user. [kind] is `design` or `build`;
  /// asking again before an answer replaces that review.
  Future<void> askReview(
    String id,
    String kind, {
    required String question,
    required String context,
    required List<Map<String, dynamic>> options,
    required List<PictureForReview> pictures,
  }) async {
    final String reviewId = randomId();
    final List<Map<String, dynamic>> kept = [];
    for (final (int index, PictureForReview picture) in pictures.indexed) {
      final String file = 'review_${reviewId}_$index';
      await _file(id, file).writeAsBytes(picture.bytes);
      kept.add({
        'label': picture.label,
        'option': ?picture.option,
        'file': file,
      });
    }
    final String askedAt = DateTime.now().asServiceTime;
    await _update(id, (feedback) {
      if (unreadFollowUpsIn(feedback.json).isNotEmpty) {
        throw _unreadFollowUp;
      }
      final Map<String, dynamic>? designReview = feedback.designReview;
      // Shown beside what was built, to compare them.
      final Map<String, dynamic>? picked = designReview
          ?.objects('pictures')
          .firstWhereOrNull(
            (picture) =>
                picture['option'] != null &&
                picture['option'] == designReview['answer'],
          );
      return feedback.withCurrentRound({
        'reviews': [
          ...feedback.currentRound.reviews.where(
            (review) => review['answeredAt'] != null,
          ),
          {
            'id': reviewId,
            'kind': kind,
            'askedAt': askedAt,
            'question': question,
            'context': context,
            'options': options,
            'pictures': [
              if (kind == 'build' && picked != null)
                {'label': 'The design you picked', 'file': picked['file']},
              ...kept,
            ],
          },
        ],
        'sessions': feedback.sessionsEnded('handedOver'),
      });
    });
  }

  /// False when that review is no longer open.
  Future<bool> answerReview(String id, Object? reviewId, String answer) async {
    bool isTaken = false;
    await _update(id, (feedback) {
      final Map<String, dynamic>? review = feedback.openReview;
      if (review == null || review['id'] != reviewId) return feedback;
      isTaken = true;
      final String answeredAt = DateTime.now().asServiceTime;
      final _ReviewExchange exchange = _ReviewExchange.of(feedback, answer);
      return _withReviewAnswered(feedback, answer, answeredAt).patched({
        'conversation': feedback.conversation
            .withExchange(
              question: exchange.question,
              askedAt: exchange.askedAt,
              pictures: exchange.pictures,
              answer: answer,
              at: answeredAt,
              isRead: false,
            )
            .messages,
      });
    });
    return isTaken;
  }

  /// Keeps what a session heard from the user or told them. Text of Claude's is
  /// the reply it ended a turn with: kept when it answers the user or leaves the
  /// feedback open, since otherwise the resolution or the review says the same.
  Future<void> say(
    String id, {
    required String from,
    required String text,
    String? question,
  }) => _update(id, (feedback) {
    final Conversation conversation = feedback.conversation;
    if (question != null && question.isNotEmpty) {
      return feedback.patched({
        'conversation': conversation
            .withExchange(
              question: question,
              answer: text,
              isAskedBySession: true,
            )
            .messages,
      });
    }
    final bool isDue =
        from == 'user' ||
        const [
          'user',
          'agent',
        ].contains(conversation.messages.lastOrNull?['from']) ||
        text.endsWith('?') ||
        !(feedback.isResolved || feedback.openReview != null);
    return isDue
        ? feedback.patched({
            'conversation': conversation
                .withMessage(from: from, text: text)
                .messages,
          })
        : feedback;
  });

  /// A session that resolved feedback and then asks the user something has not
  /// finished: the feedback it closed last is its own again, until it resolves
  /// it again. One that still has other feedback open asks under that.
  Future<void> reopenForQuestion(String claudeSessionId) async {
    final List<StoredFeedback> every = await all();
    if (every.any(
      (feedback) => feedback.openSession?.isOf(claudeSessionId) ?? false,
    )) {
      return;
    }
    final List<StoredFeedback> closedByAsker = [
      for (final feedback in every)
        if (feedback.currentRound.sessions.lastOrNull case final resolving?
            when resolving.end == 'resolved' && resolving.isOf(claudeSessionId))
          feedback,
    ];
    mergeSort(
      closedByAsker,
      compare: (a, b) => b.currentRound.sessions.last.endedAt!.compareTo(
        a.currentRound.sessions.last.endedAt!,
      ),
    );
    if (closedByAsker.isEmpty) return;
    await _update(closedByAsker.first.id, (feedback) {
      final Map<String, dynamic>? result = feedback.currentRound.result;
      if (result == null) return feedback;
      return feedback
          .withLatestSession({'end': null, 'endedAt': null})
          .withCurrentRound({
            'result': null,
            // Resolving again builds on it, pictures and first time included.
            'earlierResult': result,
          })
          .patched({
            'conversation': _withResult(feedback.conversation, result).messages,
          });
    });
  }

  /// Keeps what a session asks with the item it is on, or keeps that up, and
  /// returns what its hook is told: the answers once there are some and the
  /// session has a bay, which are then taken, and which pictures are still to be
  /// sent. Null, and nothing is kept, when the session has no open item.
  ///
  /// [asked] is as [QuestionBoard.keep] takes it, and names the asking session as
  /// `claudeSession`. A hook that does not is known by the `title`, the name of
  /// the session started for an item.
  Future<Map<String, dynamic>?> keepQuestion(
    String filedUnder,
    Map<String, dynamic> asked,
  ) => _inTurn(() async {
    final List<StoredFeedback> every = await all();
    final StoredFeedback? keeper = every.firstWhereOrNull(
      (feedback) => feedback.sessionsOfAllRounds.any(
        (session) => session.hasAsked(filedUnder, asked['id']),
      ),
    );
    if (keeper == null) {
      final StoredFeedback? about = _itemAskedAbout(asked, every);
      if (about == null) return null;
      final question = SessionQuestion({
        'id': asked['id'],
        'filedUnder': filedUnder,
        'askedAt': DateTime.now().asServiceTime,
        'context': ?asked['context'],
        'questions': asked['questions'],
        'pictures': [
          for (final (index, picture) in asked.objects('pictures').indexed)
            {...picture, 'file': 'question_${filedUnder}_$index'},
        ],
      });
      await _write(about.withLatestSession({'question': question.json}));
      return {
        'answers': null,
        'missingPictures': await _missingPictures(about.id, question),
      };
    }
    final SessionQuestion? question = keeper.openSession?.question;
    // Closed since: whoever has the item now got the answer another way.
    if (question == null ||
        !keeper.openSession!.hasAsked(filedUnder, asked['id'])) {
      return const {'answers': null, 'missingPictures': <int>[]};
    }
    if (!question.isSettled && question.bayGivenAt != null) {
      await _write(_withQuestionSettled(keeper, 'byHook'));
    }
    return {
      // Told again to a hook that missed the reply.
      'answers':
          (!question.isSettled && question.bayGivenAt != null) ||
              question.wasTakenByHook
          ? question.answers
          : null,
      'missingPictures': question.isOpen
          ? await _missingPictures(keeper.id, question)
          : const <int>[],
    };
  });

  /// The open item that the session asking [asked] has: of several, the one it
  /// was started for.
  static StoredFeedback? _itemAskedAbout(
    Map<String, dynamic> asked,
    List<StoredFeedback> every,
  ) {
    final String? asker = asked.text('claudeSession');
    bool isNamedFor(StoredFeedback feedback) =>
        asked['title'] == 'Feedback ${feedback.id.substring(0, 8)}';
    final List<StoredFeedback> its = [
      for (final feedback in every)
        if (feedback.openSession case final session?
            when asker != null && session.claudeSession != null
                ? session.isOf(asker)
                : isNamedFor(feedback))
          feedback,
    ];
    return its.firstWhereOrNull(isNamedFor) ?? its.firstOrNull;
  }

  Future<List<int>> _missingPictures(
    String id,
    SessionQuestion question,
  ) async => [
    for (final (index, picture) in question.pictures.indexed)
      if (!await _file(id, picture.text('file')!).exists()) index,
  ];

  static StoredFeedback _withQuestionSettled(
    StoredFeedback feedback,
    String settled,
  ) => feedback.withLatestSession({
    'question': feedback.openSession!.question!.json.patched({
      'settled': settled,
      'settledAt': DateTime.now().asServiceTime,
    }),
  });

  /// Whether that question was ever kept with an item.
  Future<bool> hasKeptQuestion(String filedUnder, String id) async =>
      (await all()).any(
        (feedback) => feedback.sessionsOfAllRounds.any(
          (session) => session.hasAsked(filedUnder, id),
        ),
      );

  Future<StoredFeedback?> _withUnsettledQuestion(String filedUnder) async =>
      (await all()).firstWhereOrNull(
        (feedback) => feedback.unsettledQuestion?.filedUnder == filedUnder,
      );

  /// False when no item has such a picture of a question.
  Future<bool> keepQuestionPicture(
    String filedUnder,
    int index,
    Uint8List bytes,
  ) async {
    final StoredFeedback? feedback = await _withUnsettledQuestion(filedUnder);
    final Map<String, dynamic>? picture = feedback?.unsettledQuestion?.pictures
        .elementAtOrNull(index);
    if (picture == null) return false;
    await _file(feedback!.id, picture.text('file')!).writeAsBytes(bytes);
    return true;
  }

  Future<Uint8List?> questionPicture(String filedUnder, int index) async {
    final StoredFeedback? feedback = await _withUnsettledQuestion(filedUnder);
    final Map<String, dynamic>? picture = feedback?.unsettledQuestion?.pictures
        .elementAtOrNull(index);
    return picture == null
        ? null
        : _readOrNull(feedback!.id, picture.text('file')!);
  }

  /// False when no item has that question open.
  Future<bool> answerQuestion(
    String filedUnder,
    Object? questionId,
    Map<String, dynamic> answers,
  ) => _inTurn(() async {
    final StoredFeedback? feedback = await _withUnsettledQuestion(filedUnder);
    final SessionQuestion? question = feedback?.unsettledQuestion;
    if (question == null || !question.isOpen || question.id != questionId) {
      return false;
    }
    await _write(
      feedback!.withLatestSession({
        'question': question.json.patched({
          'answers': answers,
          'answeredAt': DateTime.now().asServiceTime,
        }),
      }),
    );
    return true;
  });

  /// It was dealt with in the session.
  Future<void> withdrawQuestion(String filedUnder) => _inTurn(() async {
    final StoredFeedback? feedback = await _withUnsettledQuestion(filedUnder);
    if (feedback != null) {
      await _write(_withQuestionSettled(feedback, 'inSession'));
    }
  });

  /// Whether an item keeps the question though its session's process is over.
  Future<bool> outlastsSession(String filedUnder) async =>
      await _withUnsettledQuestion(filedUnder) != null;

  /// Writes what the user attached to [messageId], and returns how it is listed.
  Future<List<Map<String, dynamic>>> _keepPictures(
    String id,
    String messageId,
    List<AttachedPicture> pictures,
  ) async {
    final List<Map<String, dynamic>> kept = [];
    for (final (int index, AttachedPicture picture) in pictures.indexed) {
      final String file = 'message_${messageId}_$index';
      await _file(id, file).writeAsBytes(picture.bytes);
      final Uint8List? markedBytes = picture.markedBytes;
      if (markedBytes != null) {
        await _file(id, '${file}_marked').writeAsBytes(markedBytes);
      }
      kept.add({
        'label': pictures.length == 1 ? 'Picture' : 'Picture ${index + 1}',
        'file': file,
        if (markedBytes != null) 'markedFile': '${file}_marked',
        'markup': ?picture.markup,
      });
    }
    return kept;
  }

  /// Adds what the user has to say since, or an `agent` they asked to. Repeating
  /// a [messageId] changes nothing. The user's answers an open review, which an
  /// agent's leaves open. Either begins another round of resolved feedback, whose
  /// result then becomes part of the conversation. With [interrupt], a session at
  /// work on it is to be interrupted for it.
  Future<void> followUp(
    String id,
    String messageId, {
    required String at,
    required String text,
    String from = 'user',
    List<AttachedPicture> pictures = const [],
    bool interrupt = false,
  }) async {
    final List<Map<String, dynamic>> kept = await _keepPictures(
      id,
      messageId,
      pictures,
    );
    final String said = text.isEmpty ? _picturesOnly : text;
    Conversation withFollowUp(Conversation conversation) =>
        conversation.withMessage(
          id: messageId,
          at: at,
          from: from,
          kind: 'followUp',
          text: said,
          pictures: kept.isEmpty ? null : kept,
        );
    await _update(id, (feedback) {
      final Conversation conversation = feedback.conversation;
      // Unsent stays so, though the sender's retry can arrive after.
      if ((feedback.json['unsentMessageIds'] as List? ?? const []).contains(
            messageId,
          ) ||
          conversation.messages.any((message) => message['id'] == messageId)) {
        return feedback;
      }
      if (from == 'user' && feedback.openReview != null) {
        final _ReviewExchange exchange = _ReviewExchange.of(feedback, said);
        final Conversation asked = conversation.withMessage(
          from: 'claude',
          text: exchange.question,
          at: exchange.askedAt,
          pictures: exchange.pictures,
        );
        return _withReviewAnswered(
          feedback,
          said,
          at,
        ).patched({'conversation': withFollowUp(asked).messages});
      }
      final Map<String, dynamic>? result = feedback.currentRound.result;
      if (result != null) {
        return feedback.patched({
          'conversation': withFollowUp(_withResult(conversation, result))
              .messages,
          'rounds': [
            ...feedback.json.objects('rounds'),
            {'sessions': <Map<String, dynamic>>[]},
          ],
        });
      }
      final bool isInterrupting =
          interrupt && feedback.openSession?.claudeSession != null;
      return (isInterrupting
              ? feedback.withLatestSession({
                  'interruptRequestedAt': DateTime.now().asServiceTime,
                })
              : feedback)
          .patched({'conversation': withFollowUp(conversation).messages});
    });
  }

  /// Unsends a follow-up no session has read, with what sending it did: an
  /// interrupt asked for it, the answer it gave a review, and the round it
  /// began, unless a session has started on that. One that has not arrived is
  /// refused when it does.
  Future<void> unsendFollowUp(String id, String messageId) async {
    List<String> pictureFiles = const [];
    await _update(id, (feedback) {
      final Map<String, dynamic>? message = feedback.conversation.messages
          .firstWhereOrNull((said) => said['id'] == messageId);
      if (message != null &&
          (message['kind'] != 'followUp' || message['isRead'] == true)) {
        throw const FeedbackRefusal(
          409,
          'A session has already read that follow-up',
        );
      }
      final Set<Object?> unsentMessageIds = {
        ...feedback.json['unsentMessageIds'] as List? ?? const [],
        messageId,
      };
      final StoredFeedback marked = feedback.patched({
        'unsentMessageIds': unsentMessageIds.toList(),
      });
      if (message == null) return marked;
      pictureFiles = [
        for (final picture in message.objects('pictures')) ...[
          picture.text('file')!,
          ?picture.text('markedFile'),
        ],
      ];
      return _withFollowUpUnsent(marked, messageId);
    });
    for (final file in pictureFiles) {
      await _removeIfPresent(_file(id, file));
    }
  }

  /// A session has read it, with these follow-ups and any answer to a review it
  /// had yet to get.
  Future<void> read(String id, List<Object?> messageIds) {
    final String pickedUpAt = DateTime.now().asServiceTime;
    bool isPickedUp(Map<String, dynamic> message) =>
        message['isRead'] != true &&
        (messageIds.contains(message['id']) ||
            (message['kind'] != 'followUp' && message['isRead'] == false));
    return _update(id, (feedback) {
      StoredFeedback read = feedback.patched({
        'conversation': [
          for (final message in feedback.conversation.messages)
            isPickedUp(message)
                ? {...message, 'isRead': true, 'pickedUpAt': pickedUpAt}
                : message,
        ],
      });
      final Map<String, dynamic>? joint = feedback.currentRound.joint;
      if (joint != null && joint['isUnread'] == true) {
        read = read.withCurrentRound({
          'joint': joint.patched({'isUnread': null}),
        });
      }
      // A request to interrupt is for what was unread then, not for a later one.
      return read.openSession == null
          ? read
          : read.withLatestSession({
              'isUnread': null,
              'interruptRequestedAt': null,
            });
    });
  }

  /// [file] is as a review, a result or a message of the conversation names it.
  Future<Uint8List?> picture(String id, String file) => _readOrNull(id, file);

  /// What the session on it reports. What is left out stays as it was. Nothing
  /// changes when no session has it: one that handed it over or closed it still
  /// reports its own end.
  Future<void> progress(String id, Map<String, dynamic> report) =>
      _update(id, (feedback) {
        final FeedbackSession? session = feedback.openSession;
        if (session == null) return feedback;
        final String now = DateTime.now().asServiceTime;
        return feedback.withLatestSession({
          'progress': SessionProgressRecord(session.progress ?? const {})
              .after(
                {...report}
                  ..remove('hasStopped')
                  ..remove('claudeAppSession'),
                now,
              )
              .json,
          'claudeAppSession': ?report['claudeAppSession'],
          'stoppedAt': report['hasStopped'] == true ? now : null,
        });
      });

  /// A summary of what a session said at [at]. It is written after the fact,
  /// so that session may be over.
  Future<void> summarizeSaid(
    String id, {
    required String at,
    required String summary,
  }) => _update(
    id,
    (feedback) => feedback.withEachProgress(
      (progress) =>
          SessionProgressRecord(progress).summarized(at, summary).json,
    ),
  );

  /// The steps the session on it means to take, and how many of them it has.
  /// One that plans it knows of it. [steps] left out, those it wrote before
  /// stay, and nothing changes unless [done] of them exist: it then returns
  /// false. [summary] says what the feedback is about and outlasts the session;
  /// left out, the one before stays.
  Future<bool> plan(
    String id, {
    List<Map<String, dynamic>>? steps,
    required int done,
    String? summary,
    String? shortName,
  }) async {
    bool isShort = false;
    await _update(id, (feedback) {
      final FeedbackSession? session = feedback.openSession;
      if (session == null) return feedback;
      final List<Map<String, dynamic>> planned =
          steps ??
          [
            for (final step in session.progress?.objects('plan') ?? const [])
              {'title': step['title'], 'item': ?step['item']},
          ];
      isShort = done > planned.length || planned.isEmpty;
      if (isShort) return feedback;
      final String now = DateTime.now().asServiceTime;
      final SessionProgressRecord progress = session.progress != null
          ? SessionProgressRecord(session.progress!)
          : const SessionProgressRecord({}).after({'step': 'Planning'}, now);
      return feedback
          .withLatestSession({
            'isUnread': null,
            'progress': progress.planned(planned, done: done, now: now).json,
          })
          .patched({'summary': ?summary, 'shortName': ?shortName});
    });
    return !isShort;
  }

  /// The session on it is done: the change is committed in its copy, and this is
  /// what the factory resolves it with once it is installed. Each ship has its
  /// own id. On resolved feedback it begins another round, so that a change made
  /// for it still has somewhere to go.
  Future<void> ship(
    String id, {
    required List<String> apps,
    required String resolution,
    String? changeSummary,
    String? preApprovalQuote,
    FixScreenshots screenshots = const FixScreenshots(),
    List<PictureForReview> screens = const [],
  }) async {
    final StoredFeedback? found = await find(id);
    if (found == null) return;
    if (unreadFollowUpsIn(found.json).isNotEmpty) throw _unreadFollowUp;
    final int round = found.isResolved
        ? found.rounds.length
        : found.rounds.length - 1;
    final Map<String, String> kept = await _keepFixScreenshots(
      found,
      screenshots,
      round: round,
    );
    final List<Map<String, String>> keptScreens = [];
    for (final (index, screen) in screens.indexed) {
      final String file = 'result_${round}_screen_$index';
      await _file(id, file).writeAsBytes(screen.bytes);
      keptScreens.add({'label': screen.label, 'file': file});
    }
    await _update(id, (feedback) {
      // Again, for one that came while the pictures were being written.
      if (unreadFollowUpsIn(feedback.json).isNotEmpty) {
        throw _unreadFollowUp;
      }
      final Map<String, dynamic>? result = feedback.currentRound.result;
      final StoredFeedback shipping = result == null
          ? feedback
          : feedback.patched({
              'conversation': _withResult(
                feedback.conversation,
                result,
              ).messages,
              'rounds': [
                ...feedback.json.objects('rounds'),
                {'sessions': <Map<String, dynamic>>[]},
              ],
            });
      return shipping.withCurrentRound({
        'sessions': shipping.sessionsEnded('shipped'),
        'shipment': {
          'id': randomId(),
          'at': DateTime.now().asServiceTime,
          'apps': apps,
          'resolution': resolution,
          'changeSummary': ?changeSummary,
          'preApprovalQuote': ?preApprovalQuote,
          ...kept,
          if (keptScreens.isNotEmpty) 'screens': keptScreens,
        },
      });
    });
  }

  /// Kept, so that a factory cut off after landing still knows what is left to
  /// do.
  Future<void> noteLanded(
    String id,
    String? shipmentId,
    Map<String, dynamic> outcome,
  ) => _update(
    id,
    (feedback) => feedback.withCurrentRound({
      'shipment': {
        ..._currentShipment(feedback, shipmentId),
        'landed': outcome,
      },
    }),
  );

  /// A pass of the factory could not get on with it for a reason of its own, not
  /// of the change's. It keeps the shipment, and counts the passes that failed.
  Future<void> noteStall(String id, String? shipmentId, String reason) =>
      _update(id, (feedback) {
        final Map<String, dynamic> shipment = _currentShipment(
          feedback,
          shipmentId,
        );
        final Map<String, dynamic>? stall = shipment.object('stall');
        return feedback.withCurrentRound({
          'shipment': {
            ...shipment,
            'stall': {
              'since': stall?['since'] ?? DateTime.now().asServiceTime,
              'count': (stall?['count'] as int? ?? 0) + 1,
              'reason': reason,
            },
          },
        });
      });

  /// The factory could not finish it, and says why. Another session takes it up.
  Future<void> sendBack(
    String id,
    String? shipmentId,
    String reason, {
    String? cause,
  }) async {
    final List<StoredFeedback> every = await all();
    await _update(id, (feedback) {
      _currentShipment(feedback, shipmentId);
      final Map<String, dynamic>? joint = feedback.currentRound.joint;
      // With the other resolved, no session is left that would do this one too.
      final bool isLeftAlone = every.any(
        (other) => other.id == joint?['withId'] && other.isResolved,
      );
      return feedback
          .withCurrentRound({
            'shipment': null,
            'sentBack': {
              'at': DateTime.now().asServiceTime,
              'cause': cause,
              'reason': reason,
            },
            if (isLeftAlone) 'joint': null,
          })
          .patched({
            'conversation': feedback.conversation
                .withMessage(from: 'claude', text: reason)
                .messages,
          });
    });
  }

  /// The ship the factory has, which [shipmentId] must be that of. One made
  /// before ships had ids has none, and is quoted without one.
  Map<String, dynamic> _currentShipment(
    StoredFeedback feedback,
    String? shipmentId,
  ) {
    final Map<String, dynamic>? shipment = feedback.currentRound.shipment;
    if (shipment == null) {
      throw const FeedbackRefusal(412, 'The factory does not have it');
    }
    if (shipment['id'] != shipmentId) {
      throw const FeedbackRefusal(412, 'A newer ship of it replaced that one');
    }
    return shipment;
  }

  Future<Map<String, String>> _keepFixScreenshots(
    StoredFeedback found,
    FixScreenshots screenshots, {
    required int round,
  }) async {
    final Map<String, String> kept = {};
    for (final MapEntry(key: moment, value: bytes) in {
      'before': screenshots.before,
      'after': screenshots.after,
    }.entries) {
      if (bytes == null) continue;
      final String file = 'result_${round}_$moment';
      kept[moment] = file;
      await _file(found.id, file).writeAsBytes(bytes);
    }
    return kept;
  }

  /// Closes it with what was done, which ticks off what is left of the resolving
  /// session's plan unless [isDropped]. Resolving again rewrites the note, its
  /// summary and any picture given, and keeps when it was first resolved.
  /// [changes] is the whole diff of every round so far; left out, the one kept
  /// stays. The factory passes the [shipmentId] it finished, and is refused once
  /// that is not what it has.
  Future<void> resolve(
    String id,
    String resolution, {
    String? shipmentId,
    String? changeSummary,
    bool isDropped = false,
    String? preApprovalQuote,
    FixScreenshots screenshots = const FixScreenshots(),
    Map<String, dynamic>? changes,
  }) async {
    final StoredFeedback? found = await find(id);
    if (found == null) return;
    if (shipmentId != null) _currentShipment(found, shipmentId);
    if (unreadFollowUpsIn(found.json).isNotEmpty) throw _unreadFollowUp;
    // What the factory already has resolves on its own, in either order.
    final List<StoredFeedback> joined = [
      for (final other in (await all()).joinedTo(id))
        if (other.currentRound.shipment == null) other,
    ];
    if (joined.isNotEmpty && !isDropped) {
      throw FeedbackRefusal(
        409,
        'Worked as one with this and not resolved yet: ${joined.map((other) => other.id).join(', ')}. '
        'Resolve each whose part has shipped, and split_feedback any that has not, so it gets a session of its own.',
      );
    }
    // What was to come of a dropped item does not go with it.
    for (final follower in joined) {
      await split(follower.id);
    }
    final Map<String, String> kept = await _keepFixScreenshots(
      found,
      screenshots,
      round: found.rounds.length - 1,
    );
    if (changes != null) await _writeChanges(id, changes);
    // Nothing landed, so what was shown of the unfinished work is not what it
    // did.
    final bool isNeverLanded =
        changes == null && found.json.object('changes')?['commitCount'] == 0;
    if (isNeverLanded) await _removeIfPresent(_file(id, 'changes.json'));
    await _update(id, (feedback) {
      // Again, for one that came while the pictures were being written.
      if (unreadFollowUpsIn(feedback.json).isNotEmpty) {
        throw _unreadFollowUp;
      }
      if (shipmentId != null) _currentShipment(feedback, shipmentId);
      final Map<String, dynamic>? result =
          feedback.currentRound.result ?? feedback.currentRound.earlierResult;
      final Map<String, dynamic>? shipment = feedback.currentRound.shipment;
      final Map<String, dynamic> resolved = <String, dynamic>{...?result}
          .patched({
            // What was not given of the shipment leaves what an earlier result
            // had.
            if (shipment != null) ...{
              'shippedAt': shipment['at'],
              for (final field in const [
                'before',
                'after',
                'screens',
                'preApprovalQuote',
              ])
                if (shipment[field] != null) field: shipment[field],
            },
            'at': result?['at'] ?? DateTime.now().asServiceTime,
            'resolution': resolution,
            if (isDropped) 'isDropped': true,
            // Left out, an earlier summary goes: it may no longer say what was
            // done.
            'changeSummary': changeSummary,
            if (preApprovalQuote != null && preApprovalQuote.isNotEmpty)
              'preApprovalQuote': preApprovalQuote,
            ...kept,
          });
      // Ticked here too, so that a question reopening the session finds them
      // ticked.
      return feedback
          .withCurrentRound({
            'sessions': feedback.sessionsEnded(
              'resolved',
              marks: {if (isDropped) 'isDropped': true},
            ),
            'earlierResult': null,
            'shipment': null,
            'block': null,
            'blocks': null,
            'result': resolved,
          })
          .withFinishedPlansTicked
          .patched({
            if (changes != null) 'changes': _countsOf(changes),
            if (changes == null && isNeverLanded) 'changes': null,
          });
    });
    for (final other in await all()) {
      if (!other.currentRound.openBlockerIds.contains(id)) continue;
      await _update(
        other.id,
        (feedback) => _withBlockers(feedback, [
          for (final blocker in feedback.currentRound.blockers)
            blocker.onId == id
                ? blocker.json.patched({
                    'resolvedAt': DateTime.now().asServiceTime,
                  })
                : blocker.json,
        ]),
      );
    }
  }

  /// Keeps the diff of unresolved feedback as it stands, or none for null. That
  /// of resolved feedback is what it put on main, and stays.
  Future<void> keepChangesSoFar(
    String id,
    Map<String, dynamic>? changes,
  ) async {
    final StoredFeedback? found = await find(id);
    if (found == null || found.isResolved) return;
    if (changes != null) {
      await _writeChanges(id, changes);
    } else {
      await _removeIfPresent(_file(id, 'changes.json'));
    }
    await _update(
      id,
      (feedback) => feedback.patched({
        'changes': changes == null ? null : _countsOf(changes),
      }),
    );
  }

  Future<Uint8List?> changesOf(String id) => _readOrNull(id, 'changes.json');

  /// [moment] is `before` or `after`.
  Future<Uint8List?> fixScreenshotOf(String id, String moment) async {
    final Object? file = (await find(id))?.currentRound.result?[moment];
    return file is String ? picture(id, file) : null;
  }

  /// The feedback as [changedFrom] what it was, written; nothing happens when
  /// there is none with that id, or [requiring] refuses it.
  Future<void> _update(
    String id,
    StoredFeedback Function(StoredFeedback feedback) changedFrom, {
    Future<void> Function()? requiring,
  }) => _inTurn(() async {
    final StoredFeedback? feedback = await find(id);
    if (feedback == null) return;
    await requiring?.call();
    await _write(changedFrom(feedback));
  });

  /// Runs [change] once those before it are written: one at a time, so a
  /// progress report cannot write over a resolve. A [change] that awaits another
  /// one in turn never ends.
  Future<T> _inTurn<T>(Future<T> Function() change) {
    final Future<T> written = _changes.then((_) => change());
    _changes = written.then((_) {}, onError: (Object _) {});
    return written;
  }

  File _file(String id, String name) => File(path.join(root, id, name));

  Future<Uint8List?> _readOrNull(String id, String name) async {
    try {
      return await _file(id, name).readAsBytes();
    } on PathNotFoundException {
      return null;
    }
  }

  Future<void> _removeIfPresent(File file) async {
    try {
      await file.delete();
    } on PathNotFoundException {
      return;
    }
  }

  Future<void> _writeChanges(String id, Map<String, dynamic> changes) =>
      _file(id, 'changes.json').writeAsString(jsonEncode(changes));

  /// Puts [feedback] on disk, then in memory; when it throws, both are as they
  /// were. Called in turn.
  Future<void> _write(StoredFeedback feedback) async {
    final String stored = const JsonEncoder.withIndent('  ')
        .convert(feedback.json);
    // Read back from the text, so that memory has what a restart would read, and
    // before writing it, so that nothing unreadable reaches the disk.
    final StoredFeedback written = _itemFrom(feedback.id, stored);
    final File file = _file(feedback.id, 'feedback.json');
    // Flushed and renamed into place, so that a crash or a power cut mid-write
    // cannot leave half a file.
    final File partial = File('${file.path}.partial');
    await partial.writeAsString(stored, flush: true);
    await partial.rename(file.path);
    _items[feedback.id] = written;
  }

  static StoredFeedback _withReviewAnswered(
    StoredFeedback feedback,
    String answer,
    String answeredAt,
  ) {
    final Object? reviewId = feedback.openReview!['id'];
    return feedback.patched({
      'rounds': [
        for (final round in feedback.json.objects('rounds'))
          round['reviews'] == null
              ? round
              : {
                  ...round,
                  'reviews': [
                    for (final review in round.objects('reviews'))
                      review['id'] == reviewId
                          ? {
                              ...review,
                              'answer': answer,
                              'answeredAt': answeredAt,
                            }
                          : review,
                  ],
                },
      ],
    });
  }

  /// [feedback] as it was had the unread follow-up [messageId] never been sent.
  static StoredFeedback _withFollowUpUnsent(
    StoredFeedback feedback,
    String messageId,
  ) {
    final Map<String, dynamic> followUp = feedback.conversation.messages
        .firstWhere((said) => said['id'] == messageId);
    List<Map<String, dynamic>> conversation = [
      for (final said in feedback.conversation.messages)
        if (said['id'] != messageId) said,
    ];
    List<Map<String, dynamic>> rounds = feedback.json.objects('rounds');
    final FeedbackRound round = feedback.currentRound;
    // Sessions that never began leave things as they were when it arrived.
    final List<FeedbackSession> begun = [
      for (final session in round.sessions)
        if (session.end != 'neverBegan') session,
    ];

    final Map<String, dynamic>? answered = round.reviews.firstWhereOrNull(
      (review) =>
          followUp['from'] == 'user' &&
          review['answeredAt'] == followUp['at'] &&
          review['answer'] == followUp['text'],
    );
    if (answered != null && (begun.isEmpty || begun.last.end == 'handedOver')) {
      final Map<String, dynamic>? next =
          unreadFollowUpsIn({'conversation': conversation}).firstWhereOrNull(
            (other) =>
                other['from'] == 'user' &&
                other.text('at')!.compareTo(followUp.text('at')!) >= 0,
          );
      rounds = [
        ...rounds.take(rounds.length - 1),
        {
          ...round.json,
          'reviews': [
            for (final review in round.reviews)
              review == answered
                  ? review.patched({
                      'answer': next?['text'],
                      'answeredAt': next?['at'],
                    })
                  : review,
          ],
        },
      ];
      if (next == null) {
        conversation = [
          for (final said in conversation)
            if (said['from'] != 'claude' || said['at'] != answered['askedAt'])
              said,
        ];
      }
    }

    final Map<String, dynamic>? reopened = rounds.length < 2
        ? null
        : rounds[rounds.length - 2].object('result');
    final int resultIndex = conversation.lastIndexWhere(
      (said) => said['kind'] == 'result' && said['at'] == reopened?['at'],
    );
    final bool isStillFollowedUp = conversation
        .skip(resultIndex + 1)
        .any((said) => said['kind'] == 'followUp');
    if (reopened != null &&
        begun.isEmpty &&
        round.result == null &&
        round.earlierResult == null &&
        resultIndex >= 0 &&
        !isStillFollowedUp) {
      rounds = rounds.sublist(0, rounds.length - 1);
      conversation = [...conversation]..removeAt(resultIndex);
    }

    final StoredFeedback changed = feedback.patched({
      'conversation': conversation,
      'rounds': rounds,
    });
    if (changed.openSession?.interruptRequestedAt == null ||
        unreadFollowUpsIn(changed.json).isNotEmpty) {
      return changed;
    }
    return changed.withLatestSession({'interruptRequestedAt': null});
  }

  /// What the list says of a diff, so that the apps need not fetch it to offer
  /// it.
  static Map<String, dynamic> _countsOf(Map<String, dynamic> changes) {
    final List<Map<String, dynamic>> repos = changes.objects('repos');
    int added = 0;
    int removed = 0;
    for (final repo in repos) {
      // Counted where git is, without whitespace changes and scratch files. A
      // diff stored without its counts is counted line by line.
      if ((repo['added'], repo['removed']) case (
        final int repoAdded,
        final int repoRemoved,
      )) {
        added += repoAdded;
        removed += repoRemoved;
        continue;
      }
      bool isInHunk = false;
      for (final line in repo.text('diff')!.split('\n')) {
        // Before a file's first hunk, `+++` and `---` name it.
        if (line.startsWith('diff --git ')) isInHunk = false;
        if (line.startsWith('@@')) isInHunk = true;
        if (!isInHunk) continue;
        if (line.startsWith('+')) added += 1;
        if (line.startsWith('-')) removed += 1;
      }
    }
    return {
      'commitCount': changes['commitCount'],
      'repoCount': repos.length,
      'added': added,
      'removed': removed,
    };
  }

  static Conversation _withResult(
    Conversation conversation,
    Map<String, dynamic> result,
  ) {
    final List<Map<String, dynamic>> pictures = [
      if (result['before'] != null)
        {'label': 'Before', 'file': result['before']},
      if (result['after'] != null) {'label': 'After', 'file': result['after']},
      ...result.objects('screens'),
    ];
    return conversation.withMessage(
      at: result.text('at'),
      from: 'claude',
      kind: 'result',
      text: result.text('resolution')!,
      pictures: pictures.isEmpty ? null : pictures,
    );
  }
}

/// The open review as Claude asked it, with the pictures an answer was about.
class const _ReviewExchange({
  required final String question,
  required final String askedAt,
  required final List<Map<String, dynamic>> pictures,
}) {
  factory of(StoredFeedback feedback, String answer) {
    final Map<String, dynamic> review = feedback.openReview!;
    final List<Map<String, dynamic>> shown = review.objects('pictures');
    final List<Map<String, dynamic>> picked = [
      for (final picture in shown)
        if (picture['option'] == answer) picture,
    ];
    final Set<Object?> designFiles = {
      if (feedback.buildReview != null)
        for (final picture
            in feedback.designReview?.objects('pictures') ??
                const <Map<String, dynamic>>[])
          picture['file'],
    };
    return _ReviewExchange(
      question: [
        review.text('context'),
        review.text('question'),
      ].nonNulls.where((part) => part.isNotEmpty).join('\n\n'),
      askedAt: review.text('askedAt')!,
      pictures: [
        for (final picture in picked.isNotEmpty ? picked : shown)
          if (!designFiles.contains(picture['file']))
            {'label': picture['label'], 'file': picture['file']},
      ],
    );
  }
}

/// How what an earlier version kept is read.
extension on StoredFeedback {
  /// Feedback saved before every review was kept has `designReview` and
  /// `buildReview` on its rounds, a design one repeated on each later round.
  StoredFeedback get withReviewsListed {
    final Set<Object?> listed = {for (final review in allReviews) review['id']};
    return patched({
      'rounds': [
        for (final round in this.json.objects('rounds'))
          _withReviewsListed(round, listed),
      ],
    });
  }

  static Map<String, dynamic> _withReviewsListed(
    Map<String, dynamic> round,
    Set<Object?> listed,
  ) {
    final List<Map<String, dynamic>> earlier = [
      for (final MapEntry(:key, value: kind) in const {
        'designReview': 'design',
        'buildReview': 'build',
      }.entries)
        if (round.object(key) case final review?
            when !listed.contains(review['id']))
          {'kind': kind, ...review},
    ];
    listed.addAll([for (final review in earlier) review['id']]);
    final Map<String, dynamic> rest = {...round}
      ..remove('designReview')
      ..remove('buildReview');
    return earlier.isEmpty
        ? rest
        : {
            ...rest,
            'reviews': [...earlier, ...rest.objects('reviews')],
          };
  }
}

/// Once feedback is resolved, or handed to the user for a review, no session on
/// it until then has anything left to do, whatever it last reported of its plan:
/// not the one that got it there, nor one it took over from. So the steps left
/// are done when each ended, and no session has to spend a report saying so.
extension on StoredFeedback {
  StoredFeedback get withFinishedPlansTicked {
    final List<FeedbackSession> sessions = sessionsOfAllRounds.toList();
    final int delivered = sessions.lastIndexWhere(
      (session) =>
          session.end == 'handedOver' ||
          (session.end == 'resolved' && session.json['isDropped'] != true),
    );
    final int finishedCount = delivered + 1;
    int index = 0;
    return patched({
      'rounds': [
        for (final round in this.json.objects('rounds'))
          {
            ...round,
            'sessions': [
              for (final session in round.objects('sessions'))
                index++ < finishedCount ? _ticked(session) : session,
            ],
          },
      ],
    });
  }

  static Map<String, dynamic> _ticked(Map<String, dynamic> session) {
    final Map<String, dynamic>? progress = session.object('progress');
    final List<Map<String, dynamic>> plan =
        progress?.objects('plan') ?? const [];
    if (plan.every((step) => step['doneAt'] != null)) return session;
    return {
      ...session,
      'progress': {
        ...progress!,
        'plan': [
          for (final step in plan)
            step.patched({'doneAt': step['doneAt'] ?? session['endedAt']}),
        ],
      },
    };
  }
}
